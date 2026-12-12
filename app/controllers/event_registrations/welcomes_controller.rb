module EventRegistrations
  class WelcomesController < ApplicationController
    before_action :set_event_registration

    def create
      authorize! @event_registration, to: :send_welcome?

      result = EventRegistrationServices::EventWelcomeInviter.call(
        event_registration: @event_registration,
        sender: current_user
      )

      if result.invited
        redirect_back_or_to registrants_event_path(@event_registration.event),
                            notice: "Welcome email sent to #{@event_registration.registrant.preferred_email}."
      else
        redirect_back_or_to registrants_event_path(@event_registration.event),
                            alert: welcome_failure_message(result)
      end
    end

    private

    def set_event_registration
      @event_registration = EventRegistration.includes(registrant: :user).find(params[:event_registration_id])
    end

    def welcome_failure_message(result)
      case result.reason
      when :revoked then "This account's access is revoked — reinstate it before sending a welcome."
      when :no_email then "The registrant has no email on file."
      when :no_user then "The registrant has no Portal account."
      else "The welcome email could not be sent."
      end
    end
  end
end
