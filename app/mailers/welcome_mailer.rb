class WelcomeMailer < ApplicationMailer
  after_action :persist_notification_email, if: -> { @notification && @mail }

  def training(user, notification: nil, sender: nil)
    @user = user
    @notification = notification
    @sender = sender
    @organization_name = Setting.app_organization_name
    @portal_url = root_url

    @mail = mail(to: user.email, subject: "Welcome to the AWBW Portal")
  end

  private

  def persist_notification_email
    NotificationServices::PersistDeliveredEmail.call(notification: @notification, mail: @mail)
  rescue => e
    Rails.logger.error("WelcomeMailer notification failed: #{e.message}")
  end
end
