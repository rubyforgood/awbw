require "rails_helper"

RSpec.describe EventRegistrationServices::FollowUpActions do
  let(:event) { create(:event) }
  let(:person) { create(:person) }
  let(:registration) { create(:event_registration, event: event, registrant: person) }

  def call(**options)
    described_class.call(event_registration: registration, person: person, **options)
  end

  it "returns the bare summary when nothing is selected" do
    result = call(send_confirmation_email: false, send_admin_fyi: false)

    expect(result.summary).to eq("Registration created.")
  end

  describe "registration confirmation" do
    it "creates the confirmation notification for the registrant" do
      expect(NotificationServices::CreateNotification).to receive(:call).with(
        noticeable: registration,
        person: person,
        kind: "event_registration_confirmation",
        recipient_role: :person,
        recipient_email: person.preferred_email,
        notification_type: 0
      )

      result = call(send_confirmation_email: true, send_admin_fyi: false)

      expect(result.summary).to include("Registration confirmation email sent")
    end
  end

  describe "admin FYI" do
    it "creates the admin notification" do
      expect(NotificationServices::CreateNotification).to receive(:call).with(
        noticeable: registration,
        kind: "event_registration_confirmation_fyi",
        recipient_role: :admin,
        recipient_email: Setting.programs_email,
        notification_type: 0
      )

      result = call(send_confirmation_email: false, send_admin_fyi: true)

      expect(result.summary).to include("Admin notification email sent")
    end
  end

  it "sends both emails together and reports both" do
    allow(NotificationServices::CreateNotification).to receive(:call)

    result = call(send_confirmation_email: true, send_admin_fyi: true)

    expect(result.summary).to eq("Registration created. Registration confirmation email sent and Admin notification email sent.")
  end

  it "does not touch user accounts" do
    registration # build the fixtures before measuring

    expect {
      call(send_confirmation_email: true, send_admin_fyi: true)
    }.not_to change(User, :count)
  end
end
