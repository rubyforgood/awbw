require "rails_helper"

RSpec.describe "People External Payer notice", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:payer) { create(:person, first_name: "External", last_name: "Payer") }

  before do
    Setting.create!(external_payer_person: payer)
    sign_in admin
  end

  it "explains the External Payer record's locks on show and edit" do
    get person_path(payer)
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Unmatched payments land here")

    get edit_person_path(payer)
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Unmatched payments land here")
  end

  it "does not show the notice on a regular person" do
    person = create(:person, :without_audit)

    get person_path(person)
    expect(response.body).not_to include("Unmatched payments land here")

    get edit_person_path(person)
    expect(response.body).not_to include("Unmatched payments land here")
  end

  it "hides the notice from non-admins" do
    sign_in create(:user)

    get person_path(payer)

    expect(response.body).not_to include("Unmatched payments land here")
  end
end
