class PasswordlessMailer < ApplicationMailer
  after_action :persist_notification_email, if: -> { @notification && @mail }

  def sign_in(passwordless_token, token: passwordless_token.token, admin_initiated: false, recipient: nil, notification: nil)
    @passwordless_token = passwordless_token
    @user = passwordless_token.user
    @token = token
    @admin_initiated = admin_initiated
    @recipient = recipient.presence || @user.email
    @notification = notification
    @url = confirm_passwordless_token_url(identifier: @passwordless_token.identifier, token: @token)
    @sign_in_url = new_user_session_url

    @mail = mail(to: @recipient, subject: email_subject)
  end

  private

  def email_subject
    return "Your AWBW Portal account is active" if @admin_initiated

    "Your AWBW Portal sign-in code"
  end

  def persist_notification_email
    NotificationServices::PersistDeliveredEmail.call(notification: @notification, mail: @mail)
  rescue => e
    Rails.logger.error("PasswordlessMailer notification failed: #{e.message}")
  end
end
