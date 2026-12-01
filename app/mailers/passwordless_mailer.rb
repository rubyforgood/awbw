class PasswordlessMailer < ApplicationMailer
  after_action :record_invite_notification, if: -> { @invite && !@preview && !Rails.env.test? }

  def sign_in(passwordless_token, token: passwordless_token.token, invite: false, sender: nil, bulk: false, preview: false)
    @passwordless_token = passwordless_token
    @user = passwordless_token.user
    @token = token
    @invite = invite
    @sender = sender
    @bulk = bulk
    @preview = preview
    @url = confirm_passwordless_token_url(identifier: @passwordless_token.identifier, token: @token)

    @mail = mail(
      to: @user.email,
      subject: invite ? "You're invited to the AWBW Portal" : "Your AWBW Portal sign-in code"
    )
  end

  private

  def record_invite_notification
    return unless @mail

    notification = NotificationServices::CreateNotification.call(
      noticeable: @user,
      person: @user.person,
      recipient_role: :person,
      recipient_email: @user.email,
      kind: "welcome_instructions",
      notification_type: 1,
      sender: @sender,
      bulk: @bulk,
      deliver: false
    )
    NotificationServices::PersistDeliveredEmail.call(notification: notification, mail: @mail)
  rescue => e
    Rails.logger.error("PasswordlessMailer notification failed: #{e.message}")
  end
end
