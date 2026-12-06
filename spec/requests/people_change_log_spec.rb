require "rails_helper"

RSpec.describe "People change log", type: :request do
  let(:person) { create(:person) }

  context "as an admin" do
    before { sign_in create(:user, :admin) }

    it_behaves_like "a page with a change log" do
      let(:record) { person }
      let(:page_path) { edit_person_path(person) }
    end

    it "lists an affiliation created by linking an organization, labeled as an affiliation" do
      affiliation = create(:affiliation, person: person, title: "Children's counselor")
      create(
        :ahoy_event,
        name: "create.affiliation",
        resource_type: "Affiliation",
        resource_id: affiliation.id,
        properties: {
          resource_type: "Affiliation", resource_id: affiliation.id, source: "Organization linking",
          attributes: { person_id: person.id, title: "Children's counselor" }
        }
      )

      get edit_person_path(person)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Children&#39;s counselor")
      expect(response.body).to match(/>\s*Affiliation\s*</)
    end
  end

  # The profile is admin-or-owner, but the change log is admin data — the owner
  # sees their own page without it.
  context "as the person themselves" do
    it "hides the change log" do
      user = create(:user, person: person)
      sign_in user

      get edit_person_path(person)

      expect(response.body).not_to include("Change log")
    end
  end
end
