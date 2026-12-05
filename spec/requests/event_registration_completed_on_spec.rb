require "rails_helper"

RSpec.describe "Correcting a registration's completion day", type: :request do
  let(:admin) { create(:user, :with_person, super_user: true) }
  let(:registrant_user) { create(:user, :with_person) }
  let(:registration) { create(:event_registration, registrant: registrant_user.person) }

  before { registration.update!(status: "attended", marked_attended_on: Date.new(2026, 11, 20)) }

  def completed_on_field
    Nokogiri::HTML(response.body).at_css("input[name='event_registration[marked_attended_on]']")
  end

  context "as an admin" do
    before { sign_in admin }

    it "shows the field with ?admin=true" do
      get edit_event_registration_path(registration, admin: true)

      expect(completed_on_field["value"]).to eq("2026-11-20")
      expect(response.body).to include("Blank means the sign-up day")
    end

    it "hides the field without ?admin=true" do
      get edit_event_registration_path(registration)

      expect(response).to have_http_status(:ok)
      expect(completed_on_field).to be_nil
    end

    it "hides the field on a registration that isn't attended" do
      registration.update!(status: "registered")

      get edit_event_registration_path(registration, admin: true)

      expect(response).to have_http_status(:ok)
      expect(completed_on_field).to be_nil
    end

    it "saves a corrected day and logs the change" do
      # The request spec client reads as a bot, which Ahoy skips by default.
      allow(Ahoy).to receive(:track_bots).and_return(true)

      patch event_registration_path(registration), params: { admin: "true", event_registration: { marked_attended_on: "2026-10-03" } }

      expect(registration.reload.marked_attended_on).to eq(Date.new(2026, 10, 3))
      changes = Ahoy::Event.where(name: "update.event_registration", resource_id: registration.id).last.properties["changes"]
      expect(changes["marked_attended_on"]).to eq("before" => "2026-11-20", "after" => "2026-10-03")
    end

    it "falls back to the sign-up day when cleared" do
      patch event_registration_path(registration), params: { event_registration: { marked_attended_on: "" } }

      expect(registration.reload.marked_attended_on).to be_nil
      expect(registration.day_marked_attended).to eq(registration.created_at.in_time_zone(Event::PROGRAM_ZONE).to_date)
    end

    it "keeps the field when a save fails" do
      allow_any_instance_of(EventRegistration).to receive(:save).and_return(false)

      patch event_registration_path(registration), params: { admin: "true", event_registration: { marked_attended_on: "2026-10-03" } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(completed_on_field).to be_present
    end
  end

  context "as the registrant" do
    before { sign_in registrant_user }

    it "can't change the day" do
      patch event_registration_path(registration), params: { event_registration: { marked_attended_on: "2026-10-03" } }

      expect(registration.reload.marked_attended_on).to eq(Date.new(2026, 11, 20))
    end
  end
end
