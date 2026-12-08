module EventRegistrationServices
  class FollowUpActions
    Result = Struct.new(:actions_taken, keyword_init: true) do
      def summary
        return "Registration created." if actions_taken.empty?
        "Registration created. #{actions_taken.to_sentence}."
      end
    end

    def self.call(event_registration:, person:, send_confirmation_email:, send_admin_fyi:)
      new(
        event_registration:,
        person:,
        send_confirmation_email:,
        send_admin_fyi:
      ).call
    end

    def initialize(event_registration:, person:, send_confirmation_email:, send_admin_fyi:)
      @event_registration = event_registration
      @person = person
      @send_confirmation_email = send_confirmation_email
      @send_admin_fyi = send_admin_fyi
      @actions_taken = []
    end

    def call
      send_registration_confirmation if @send_confirmation_email
      send_admin_fyi_notification if @send_admin_fyi

      Result.new(actions_taken: @actions_taken)
    end

    private

    def send_registration_confirmation
      email = @person.preferred_email
      return if email.blank?

      NotificationServices::CreateNotification.call(
        noticeable: @event_registration,
        person: @person,
        kind: "event_registration_confirmation",
        recipient_role: :person,
        recipient_email: email,
        notification_type: 0
      )

      @actions_taken << "Registration confirmation email sent"
    end

    def send_admin_fyi_notification
      NotificationServices::CreateNotification.call(
        noticeable: @event_registration,
        kind: "event_registration_confirmation_fyi",
        recipient_role: :admin,
        recipient_email: Setting.programs_email,
        notification_type: 0
      )

      @actions_taken << "Admin notification email sent"
    end
  end
end
