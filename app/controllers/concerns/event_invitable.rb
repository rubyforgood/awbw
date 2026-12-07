# Unlocks an invite-only event for the rest of the browser session once the visitor
# arrives with its invite link (?invite=) or their registration ticket slug (?reg=).
# The stored token is re-checked on every request, so resetting the link revokes it.
module EventInvitable
  extend ActiveSupport::Concern

  included do
    authorize :event_invites, through: :event_invites
  end

  private

  def event_invites
    session[:event_invites] || {}
  end

  def remember_event_invite
    return unless @event&.invite_only?
    return unless @event.invite_token_matches?(params[:invite]) || registrant_ticket_for_event?

    session[:event_invites] = event_invites.merge(@event.id.to_s => @event.invite_token)
  end

  def registrant_ticket_for_event?
    params[:reg].present? && @event.event_registrations.active.exists?(slug: params[:reg].to_s)
  end
end
