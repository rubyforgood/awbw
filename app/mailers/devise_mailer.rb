class DeviseMailer < Devise::Mailer
  layout "mailer"

  helper ApplicationHelper
  include Rails.application.routes.url_helpers

  before_action :set_branding
  # Skipped when rendering an on-page preview (e.g. the bulk invite picker), so
  # previewing the email doesn't log a notification or emit an auth event.
  after_action :create_notification_record, unless: :preview?
  after_action :track_devise_email_event, unless: :preview?

  default from: -> { ApplicationMailer.sender }
  default reply_to: -> { Setting.programs_email }

  def confirmation_instructions(record, token, opts = {})
    # Preview requests render the body only; the after_actions above are skipped.
    @preview = opts.delete(:preview) { false }
    # The invite sender arrives as a plain id in opts (GlobalID-safe for async
    # delivery); pull it out before super so Devise doesn't fold it into the headers.
    @confirmation_sender_id = opts.delete(:sender_id)
    # Set when this confirmation is part of a bulk invite send, so the logged
    # communication is flagged bulk. Pulled out before super for the same reason.
    @confirmation_bulk = opts.delete(:bulk) { false }
    @record = record
    @token  = token
    @user = record
    @reconfirmation = record.pending_reconfirmation?

    opts[:subject] = if @reconfirmation
      "AWBW Portal: Confirm your new email address"
    else
      "AWBW Portal: Confirm your email address for #{record.full_name}"
    end
    @mail = super
  end

  def unlock_instructions(record, token, opts = {})
    @record = record
    @token  = token
    opts[:subject] = "AWBW Portal: Unlock instructions for #{record.full_name}"
    @mail   = super
  end

  def default_url_options
    Rails.application.config.action_mailer.default_url_options
  end

  protected

  def set_branding
    @organization_name = Setting.app_organization_name
  end

  private

  def preview?
    @preview == true
  end

  def notification_kind_for_devise_action
    {
      "confirmation_instructions"   => "account_confirmation",
      "unlock_instructions"         => "account_unlock"
    }
  end

  def create_notification_record
    return if Rails.env.test?
    return unless @mail && @record

    kind = notification_kind_for_devise_action[action_name]

    # For email changes (reconfirmation), use account_email_change_requested instead
    if action_name == "confirmation_instructions" && @record.try(:pending_reconfirmation?)
      kind = "account_email_change_requested"
    end

    return unless kind # don’t create fyi emails for Devise mailers you don’t care about

    recipient_email = (kind == "account_email_change_requested") ? @record.unconfirmed_email : @record.email

    notification = NotificationServices::CreateNotification.call(
      noticeable: @record,
      person: @record.try(:person),
      recipient_role: :person,
      recipient_email: recipient_email,
      kind: kind,
      notification_type: 1,
      sender: confirmation_sender, # the staff member who triggered it, when one did
      bulk: @confirmation_bulk || false, # part of a bulk invite send (only ever set on confirmations)
      deliver: false # Devise already sent the email, so no need to deliver via the job
    )

    NotificationServices::PersistDeliveredEmail.call(
      notification: notification,
      mail: @mail # record the Devise email that was just sent
    )
  rescue => e
    Rails.logger.error("DeviseMailer#create_notification_record failed: #{e.message}")
    notification&.record_error!(e) if notification&.persisted?
  end

  def track_devise_email_event
    return unless @record.is_a?(User)

    event_name = {
      "confirmation_instructions" => "auth.confirmation_email_sent",
      "unlock_instructions" => "auth.unlock_email_sent"
    }[action_name]

    # For email changes (reconfirmation), use a specific event name
    if action_name == "confirmation_instructions" && @record.try(:pending_reconfirmation?)
      event_name = "auth.email_change_requested_email_sent"
    end

    return unless event_name

    properties = { record_id: @record.id, record_type: "User" }

    if event_name == "auth.email_change_requested_email_sent"
      properties[:changes] = { email: { after: @record.unconfirmed_email } }
    end

    Analytics::AhoyTracker.track_auth_event(
      event_name,
      properties,
      user: confirmation_sender || Current.user
    )
  end

  # The staff member who triggered this confirmation, resolved from the id passed
  # through the mailer opts. Memoized so create_notification_record and
  # track_devise_email_event share one lookup.
  def confirmation_sender
    return @confirmation_sender if defined?(@confirmation_sender)
    @confirmation_sender = @confirmation_sender_id ? User.find_by(id: @confirmation_sender_id) : nil
  end
end
