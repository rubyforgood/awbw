module EventRegistrationServices
  class EventWelcomeInviter
    Result = Data.define(:invited, :reason)

    def self.call(event_registration:, sender: nil, bulk: false)
      new(event_registration:, sender:, bulk:).call
    end

    def initialize(event_registration:, sender: nil, bulk: false)
      @event_registration = event_registration
      @person = event_registration.registrant
      @event = event_registration.event
      @sender = sender
      @bulk = bulk
    end

    def call
      email = @person.preferred_email.to_s.strip
      return Result.new(invited: false, reason: :no_email) if email.blank? || PlaceholderEmail.match?(email)

      user = @person.user || UserServices::CreateAccount.call(person: @person, created_by: @sender)
      return Result.new(invited: false, reason: :no_user) unless user
      return Result.new(invited: false, reason: :revoked) if user.basic_revoked_at.present?

      AccountRoles.grant!(user, :basic, by: @sender)

      notification = nil
      EventRegistration.transaction do
        notification = record_welcome(email)
        @event_registration.update!(welcome_sent_at: Time.current)
      end
      WelcomeMailer.training(user, notification:).deliver_later

      comp_membership
      Result.new(invited: true, reason: nil)
    end

    private

    def record_welcome(email)
      NotificationServices::CreateNotification.call(
        noticeable: @event_registration,
        person: @person,
        recipient_role: :person,
        recipient_email: email,
        kind: "welcome_instructions",
        notification_type: 1,
        sender: @sender,
        bulk: @bulk,
        deliver: false
      )
    end

    def comp_membership
      return unless @event.facilitator_training? && !@event.on_demand?

      @person.reload if @person.changed?
      Membership::Start.call(person: @person)
    end
  end
end
