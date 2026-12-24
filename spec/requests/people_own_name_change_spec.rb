require "rails_helper"

RSpec.describe "Logging name changes", type: :request do
  let(:owner_user) { create(:user, :with_person) }
  let(:person) { owner_user.person }

  before do
    person.update!(first_name: "Jane", middle_name: "Ann", last_name: "Smith", legal_first_name: nil)
    sign_in owner_user
  end

  it "logs every name field that changed as one resolved request from them" do
    expect {
      patch person_path(person), params: { person: { first_name: "Janet", middle_name: "", last_name: "Doe", legal_first_name: "Jane" } }
    }.to change(ProfileChangeRequest, :count).by(1)

    expect(person.profile_change_requests.sole).to have_attributes(
      field: "name", status: "resolved", resolution_method: "approved", requested_by: owner_user, reviewed_by: nil,
      reviewed_at: be_present,
      details: "First name: Jane → Janet\nMiddle name: Ann → (blank)\nLast name: Smith → Doe\nOther first name: (blank) → Jane"
    )
  end

  it "emails nobody" do
    expect { patch person_path(person), params: { person: { last_name: "Doe" } } }.not_to change(Notification, :count)
  end

  it "leaves a pending request open" do
    pending_request = create(:profile_change_request, :other, person: person, requested_by: owner_user)

    patch person_path(person), params: { person: { last_name: "Doe" } }

    expect(pending_request.reload).to be_pending
    expect(person.profile_change_requests.resolved.count).to eq(1)
  end

  it "logs nothing when the name stays the same" do
    expect {
      patch person_path(person), params: { person: { first_name: "Jane ", middle_name: "Ann", last_name: "Smith", legal_first_name: "", bio: "New bio" } }
    }.not_to change(ProfileChangeRequest, :count)

    expect(person.reload.bio).to eq("New bio")
  end

  it "logs nothing when the save fails" do
    expect {
      patch person_path(person), params: { person: { first_name: "", last_name: "Doe" } }
    }.not_to change(ProfileChangeRequest, :count)

    expect(response).to have_http_status(:unprocessable_content)
  end

  context "as an admin" do
    let(:owner_user) { create(:user, :admin, :with_person) }

    it "logs their own name change" do
      patch person_path(person), params: { person: { last_name: "Doe" } }

      expect(person.profile_change_requests.sole).to have_attributes(status: "resolved", requested_by: owner_user)
    end

    it "logs renaming someone else as a staff-filed request" do
      other = create(:person, last_name: "Rivera")

      patch person_path(other), params: { person: { last_name: "Doe" } }

      expect(other.reload.last_name).to eq("Doe")
      expect(other.profile_change_requests.sole).to have_attributes(
        status: "resolved", requested_by: owner_user, details: "Last name: Rivera → Doe"
      ).and be_staff_filed
    end

    it "shows the change in the resolved queue" do
      patch person_path(person), params: { person: { last_name: "Doe" } }

      get profile_change_requests_path(status: "resolved"), headers: { "Turbo-Frame" => "profile_change_requests_results" }

      expect(response.body).to include("Last name: Smith → Doe").and include("Auto-applied")
    end
  end
end
