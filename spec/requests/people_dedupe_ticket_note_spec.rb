require "rails_helper"

RSpec.describe "People dedupe — shared-event ticket note", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:event) { create(:event) }
  let(:keep) { create(:person) }
  let(:duplicate) { create(:person) }
  let!(:keep_reg) { create(:event_registration, registrant: keep, event: event) }
  let!(:delete_reg) { create(:event_registration, registrant: duplicate, event: event) }

  before { sign_in admin }

  it "shows which ticket link stops working and which keeps working, with each side's emails" do
    create(:notification, noticeable: delete_reg, person_id: duplicate.id, delivered_at: 1.day.ago,
      email_subject: "Lost ticket email", email_body_text: "https://example.com/registration/#{delete_reg.slug}")
    create(:notification, noticeable: keep_reg, person_id: keep.id, delivered_at: 1.day.ago,
      email_subject: "Kept ticket email", email_body_text: "https://example.com/registration/#{keep_reg.slug}")

    get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: duplicate.id)

    expect(response.body).to include("Stops working: </span>", "(#{delete_reg.slug}):", "Lost ticket email")
    expect(response.body).to include("Keeps working: </span>", "(#{keep_reg.slug}):", "Kept ticket email")
  end
end
