require "rails_helper"

RSpec.describe "People affiliation dates", type: :request do
  let(:admin) { create(:user, :admin) }

  before { sign_in admin }

  describe "GET /people/:id/edit" do
    it "caps the affiliation date pickers at four-digit years" do
      person = create(:person)
      create(:affiliation, person: person, organization: create(:organization))

      get edit_person_path(person)

      start_input = Capybara.string(response.body).find("input[name*='[affiliations_attributes]'][name$='[start_date]']")
      expect(start_input[:min]).to eq("1900-01-01")
      expect(start_input[:max]).to eq("2100-12-31")
    end
  end

  describe "PATCH /people/:id" do
    it "re-renders the form with an error for a typo year instead of crashing" do
      person = create(:person, first_name: "Original")
      affiliation = create(:affiliation, person: person, organization: create(:organization))

      patch person_path(person), params: {
        person: {
          first_name: "Edited",
          affiliations_attributes: { "0" => { id: affiliation.id, start_date: "20205-06-01" } }
        }
      }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("must have a year between 1900 and 2100")
      expect(response.body).to include("Edited")
      expect(person.reload.first_name).to eq("Original")
    end
  end
end
