module EventRegistrations
  class AccountsController < ApplicationController
    before_action :set_event_registration

    def create
      authorize! @event_registration, to: :manage_account_access?

      access = EventRegistrationServices::GrantPortalAccess.call(
        person: @event_registration.registrant,
        by: current_user
      )

      redirect_back_or_to registrants_event_path(@event_registration.event),
                          notice: grant_access_notice(access)
    end

    def update
      authorize! @event_registration, to: :manage_account_access?

      person = @event_registration.registrant
      if person.user&.inactive?
        redirect_back_or_to registrants_event_path(@event_registration.event),
                            alert: "This account is inactive — reactivate it before granting access."
        return
      end

      AccountRoles.grant!(person.user, :basic, by: current_user) if person.user

      redirect_back_or_to registrants_event_path(@event_registration.event),
                          notice: "Portal access restored for #{person.preferred_email}."
    end

    private

    def set_event_registration
      @event_registration = EventRegistration.includes(registrant: :user).find(params[:event_registration_id])
    end

    def grant_access_notice(access)
      case access.status
      when :granted then "Portal access granted to #{access.user&.email || "the registrant"}."
      when :already_has_access then "#{access.user&.email || "This account"} already has Portal access."
      when :revoked then "This account's access is revoked — regrant it first."
      when :locked then "This account is locked."
      when :inactive then "This account is inactive — reactivate it before granting access."
      when :email_taken then "That email belongs to another account."
      when :no_email then "The registrant has no email on file."
      else "Portal access could not be granted."
      end
    end
  end
end
