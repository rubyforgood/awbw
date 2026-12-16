require "rails_helper"

RSpec.describe RemoteSearchable do
  describe ".remote_searchable_by_registrant" do
    let(:registrant) { create(:person, first_name: "Fay", last_name: "Finder", email: "fay.finder@example.com") }
    let(:event) { create(:event, title: "Quiet Retreat") }
    let!(:event_registration) { create(:event_registration, registrant: registrant, event: event) }
    let!(:ce_registration) { create(:continuing_education_registration, event_registration: event_registration) }

    def expect_matches(query)
      expect(EventRegistration.remote_search(query)).to include(event_registration)
      expect(ContinuingEducationRegistration.remote_search(query)).to include(ce_registration)
    end

    it "matches registrant name, email and event title for both models" do
      expect_matches("Finder")
      expect_matches("fay.finder@example.com")
      expect_matches("Retreat")
    end

    it "returns none for a blank query" do
      expect(EventRegistration.remote_search("")).to be_empty
      expect(ContinuingEducationRegistration.remote_search("")).to be_empty
    end
  end
end
