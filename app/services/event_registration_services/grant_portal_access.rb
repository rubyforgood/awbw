module EventRegistrationServices
  class GrantPortalAccess
    Result = Struct.new(:user, :status, :existing_user, keyword_init: true) do
      def granted? = status == :granted
      def review? = %i[email_taken no_email no_user locked inactive revoked].include?(status)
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
      return Result.new(status: :no_email) if email.blank? || PlaceholderEmail.match?(email)

      existing = User.find_by(email: email)

      if existing && existing.person_id != @person.id
        return Result.new(status: :email_taken, existing_user: existing)
      end

      user = @person.user || existing
      if user.nil?
        user = UserServices::CreateAccount.call(person: @person, created_by: @by)
        return Result.new(status: :no_user) unless user
      end

      return Result.new(user: user, status: :inactive) if user.inactive?

      blocked_status = case
      when user.basic_access? then :already_has_access
      when user.basic_revoked_at.present? then :revoked
      when user.locked_at.present? then :locked
      end

      return Result.new(user: user, status: blocked_status) if blocked_status

      AccountRoles.grant!(user, :basic, by: @by)
      Result.new(user: user, status: :granted)
    end
  end
end
