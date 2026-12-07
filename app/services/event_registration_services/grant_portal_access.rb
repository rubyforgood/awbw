module EventRegistrationServices
  class GrantPortalAccess
    Result = Struct.new(:user, :status, :existing_user, keyword_init: true) do
      def granted? = status == :granted
      def review? = %i[email_taken no_email no_user locked revoked].include?(status)
    end

    def self.call(person:, by: nil)
      new(person:, by:).call
    end

    def initialize(person:, by: nil)
      @person = person
      @by = by
    end

    def call
      return Result.new(status: :no_person) if @person.nil?

      email = @person.preferred_email.to_s.strip.downcase
      existing = email.present? ? User.find_by(email: email) : nil

      if existing && existing.person_id != @person.id
        return Result.new(status: :email_taken, existing_user: existing)
      end

      user = @person.user || existing
      if user.nil?
        return Result.new(status: :no_email) if email.blank?

        user = create_user(email)
        return Result.new(status: :no_user) unless user
      end

      blocked_status = case
      when user.basic_access? then :already_has_access
      when user.basic_revoked_at.present? then :revoked
      when user.locked_at.present? then :locked
      end

      return Result.new(user: user, status: blocked_status) if blocked_status

      AccountRoles.grant!(user, :basic, by: @by)
      Result.new(user: user, status: :granted)
    end

    private

    def create_user(email)
      password = SecureRandom.hex(8)
      user = User.new(
        email: email,
        password: password,
        password_confirmation: password,
        person: @person,
        created_by: @by,
        updated_by: @by
      )
      user.skip_confirmation_notification!
      user.save ? user : nil
    end
  end
end
