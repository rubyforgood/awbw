require "rails_helper"

RSpec.describe NotificationServices::PersistDeliveredEmail do
  let(:mail) { ActionMailer::Base.mail(from: "programs@example.com", to: "gone@example.com", subject: "Hi", body: "Hi") }

  it "marks the notification delivered" do
    notification = create(:notification, recipient_email: "gone@example.com")

    described_class.call(notification: notification, mail: mail)

    expect(notification.reload).to be_delivered
  end

  it "records a not-sent reason when the recipient is deceased" do
    create(:person, email: "gone@example.com", deceased: true)
    notification = create(:notification, recipient_email: "gone@example.com")

    described_class.call(notification: notification, mail: mail)

    notification.reload
    expect(notification).not_to be_delivered
    expect(notification.error_message).to eq DeceasedRecipientFilter::SUPPRESSED_MESSAGE
  end
end
