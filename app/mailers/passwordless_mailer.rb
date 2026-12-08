class PasswordlessMailer < ApplicationMailer
  after_action :persist_notification_email, if: -> { @notification && @mail }

  def sign_in(passwordless_token, token: passwordless_token.token, invite: false, sender: nil, bulk: false, preview: false, notification: nil)
    @passwordless_token = passwordless_token
    @user = passwordless_token.user
    @token = token
    @invite = invite
    @sender = sender
    @bulk = bulk
    @preview = preview
    @notification = notification
    @url = confirm_passwordless_token_url(identifier: @passwordless_token.identifier, token: @token)

    @mail = mail(
      to: @user.email,
      subject: invite ? "You're invited to the AWBW Portal" : "Your AWBW Portal sign-in code"
    )
  end

  private

  def persist_notification_email
    NotificationServices::PersistDeliveredEmail.call(notification: @notification, mail: @mail)
  rescue => e
    Rails.logger.error("PasswordlessMailer notification failed: #{e.message}")
  end
end
