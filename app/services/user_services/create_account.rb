module UserServices
  class CreateAccount
    def self.call(person:, created_by: nil)
      new(person:, created_by:).call
    end

    def initialize(person:, created_by: nil)
      @person = person
      @created_by = created_by
    end

    def call
      return @person.user if @person.user.present?

      email = @person.preferred_email.to_s.strip
      return if email.blank? || PlaceholderEmail.match?(email)

      password = SecureRandom.hex(8)
      user = User.new(
        email: email,
        password: password,
        password_confirmation: password,
        person: @person,
        created_by: @created_by,
        updated_by: @created_by
      )
      user.skip_confirmation_notification!
      return unless user.save

      @person.reload
      @person.user
    end
  end
end
