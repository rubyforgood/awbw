require "rails_helper"

RSpec.describe "Pending login email badge", type: :request do
  let(:owner_user) { create(:user, :with_person, email: "owner@example.com") }
  let(:person) { owner_user.person }

  before do
    create(:profile_change_request, :primary_email, person: person, requested_by: owner_user,
                                                     requested_value: "new@example.com")
  end

  it "shows the pending login email to an admin on the person profile" do
    sign_in create(:user, :admin)

    get person_path(person)

    expect(response.body).to include("New login email:", "new@example.com", "pending approval")
  end

  it "shows the pending login email to the owner on the person profile and edit form" do
    sign_in owner_user

    get person_path(person)
    expect(response.body).to include("New login email:", "new@example.com", "pending approval")

    get edit_person_path(person)
    expect(response.body).to include("New login email:", "new@example.com", "pending approval")
  end

  it "hides the pending login email from a non-owner viewing a published profile" do
    create(:affiliation, :facilitator, person: person, start_date: 1.year.ago)
    person.update!(profile_is_searchable: true)
    sign_in create(:user, :facilitator)

    get person_path(person)

    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include("New login email:", "new@example.com")
  end

  it "shows the pending login email to an admin in the snapshot and user account" do
    sign_in create(:user, :admin)

    get person_snapshot_path(person)
    expect(response.body).to include("New login email:", "new@example.com", "pending approval")

    get user_path(owner_user)
    expect(response.body).to include("New login email:", "new@example.com", "pending approval")
  end
end
