class NotificationMailerJob < ApplicationJob
  queue_as :default

  # Belt-and-suspenders against the enqueue-before-commit race (also covers
  # replica lag): a find that misses retries rather than failing silently, since
  # a missing-at-first-read notification is almost always just not-yet-visible.
  retry_on ActiveRecord::RecordNotFound, wait: :polynomially_longer, attempts: 3

  def perform(notification_id, persist_delivered_email: true)
    notification = Notification.find(notification_id)

    mailer_map = {
      "idea_submitted"       => ->(n) { NotificationMailer.idea_submitted(n) },
      "idea_submitted_fyi"   => ->(n) { NotificationMailer.idea_submitted_fyi(n) },
      "story_promoted"       => ->(n) { NotificationMailer.story_promoted(n) },
      "story_promoted_fyi"   => ->(n) { NotificationMailer.story_promoted_fyi(n) },
      "story_shared_with_funder" => ->(n) { NotificationMailer.story_shared_with_funder(n) },
      "workshop_promoted"    => ->(n) { NotificationMailer.workshop_promoted(n) },
      "workshop_promoted_fyi" => ->(n) { NotificationMailer.workshop_promoted_fyi(n) },
      "workshop_variation_promoted" => ->(n) { NotificationMailer.workshop_variation_promoted(n) },
      "workshop_variation_promoted_fyi" => ->(n) { NotificationMailer.workshop_variation_promoted_fyi(n) },
      "workshop_log_submitted"     => ->(n) { NotificationMailer.workshop_log_submitted(n) },
      "workshop_log_submitted_fyi" => ->(n) { NotificationMailer.workshop_log_submitted_fyi(n) },
      "reset_password_fyi"   => ->(n) { NotificationMailer.reset_password_fyi(n) },
      "account_email_changed" => ->(n) { NotificationMailer.account_email_changed(n) },
      "event_registration_confirmation" => ->(n) { EventMailer.event_registration_confirmation(n.noticeable) },
      "event_registration_confirmation_fyi" => ->(n) { NotificationMailer.event_registration_confirmation_fyi(n) },
      "event_registration_duplicate" => ->(n) { EventMailer.event_registration_confirmation(n.noticeable, duplicate: true, changes_message: n.custom_message) },
      "event_registration_duplicate_fyi" => ->(n) { NotificationMailer.event_registration_duplicate_fyi(n) },
      "event_registration_cancelled" => ->(n) { EventMailer.event_registration_cancelled(n.noticeable) },
      "event_registration_cancelled_fyi" => ->(n) { NotificationMailer.event_registration_cancelled_fyi(n) },
      "event_registration_reminder" => ->(n) { EventMailer.event_registration_reminder(n.noticeable, custom_message: n.custom_message, custom_subject: n.custom_subject, hide_event_card: n.hide_event_card, hide_ticket_button: n.hide_ticket_button, hide_ce_deadlines: n.hide_ce_deadlines, linked_callout: n.linked_callout, linked_resource: n.linked_resource) },
      "bulk_payment_confirmation" => ->(n) { EventMailer.bulk_payment_confirmation(n.noticeable) },
      "bulk_payment_confirmation_fyi" => ->(n) { NotificationMailer.bulk_payment_confirmation_fyi(n) },
      "form_submission_confirmation" => ->(n) { NotificationMailer.form_submission_confirmation(n) },
      "form_submission_confirmation_fyi" => ->(n) { NotificationMailer.form_submission_confirmation_fyi(n) },
      "form_link_request" => ->(n) { NotificationMailer.form_link_request(n) },
      "profile_change_requested" => ->(n) { NotificationMailer.profile_change_requested(n) },
      "profile_change_requested_fyi" => ->(n) { NotificationMailer.profile_change_requested_fyi(n) },
      "profile_change_reviewed" => ->(n) { NotificationMailer.profile_change_reviewed(n) },
      "membership_invoice" => ->(n) { NotificationMailer.membership_invoice(n) }
    }

    mailer = mailer_map[notification.kind]&.call(notification)
    raise "Unknown notification kind: #{notification.kind}" unless mailer

    Notification.transaction do
      notification.lock!
      return if notification.delivered_at.present?

      mailer.deliver_now

      NotificationServices::PersistDeliveredEmail.call(
        notification: notification,
        mail: mailer
      ) if persist_delivered_email
    end
  rescue => e
    notification&.record_error!(e)
    raise
  end
end
