require "rails_helper"

RSpec.describe "Searching people by a requested name or email", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:person) { create(:person, first_name: "Marisol", last_name: "Oldname") }
  let!(:facilitator_affiliation) { create(:affiliation, :facilitator, person: person) }

  before do
    create(:profile_change_request, :other, person: person, details: "My last name is now Quillfeather.")
    create(:profile_change_request, :primary_email, person: person, requested_value: "fresh@newmail.org")
  end

  def frame_body(path, frame, params)
    get path, params: params, headers: { "Turbo-Frame" => frame, "Accept" => "text/html" }
    expect(response).to have_http_status(:ok)
    response.body
  end

  context "as an admin" do
    before { sign_in admin }

    it "finds the person on the people, affiliations and licenses indexes" do
      create(:professional_license, person: person)

      expect(frame_body(people_path, "people_results", name_email: "Quillfeather")).to include("Oldname")
      expect(frame_body(affiliations_path, "affiliations_results", query: "fresh@newmail")).to include("Oldname")
      expect(frame_body(professional_licenses_path, "professional_licenses_results", person_query: "Quillfeather")).to include("Oldname")
    end

    it "finds someone by the name they had before changing it on their own profile" do
      owner = create(:user, :with_person)
      owner.person.update!(first_name: "Odalys", last_name: "Fernhollow")
      sign_in owner
      patch person_path(owner.person), params: { person: { last_name: "Brightwater" } }
      sign_in admin

      expect(frame_body(people_path, "people_results", name_email: "Odalys Fernhollow")).to include("Brightwater")
    end

    it "finds the person's login on the users index" do
      create(:user, person: person, email: "marisol@oldmail.org")

      expect(frame_body(users_path, "users_results", search: "Quillfeather")).to include("Marisol Oldname")
    end

    it "finds an attendee" do
      create(:event_registration, registrant: person, status: "attended")

      expect(frame_body(attendees_events_path, "attendees_results", name_email: "Quillfeather", event_type: "all")).to include("Oldname")
    end

    it "finds a registrant on the event's registrants page" do
      registration = create(:event_registration, registrant: person)

      get registrants_event_path(registration.event), params: { keyword: "Quillfeather" }
      expect(response.body).to include("Oldname")
    end

    it "finds the person in the pickers" do
      %w[person person_dedupe person_or_organization].each do |model|
        get "/search/#{model}", params: { q: "Marisol Quillfeather" }
        expect(response.parsed_body.map { |row| row["label"] }).to include(a_string_including("Oldname"))
      end
    end
  end

  context "as a facilitator" do
    before { sign_in create(:user, :facilitator) }

    it "keeps change requests out of the results" do
      expect(frame_body(people_path, "people_results", name_email: "Marisol")).to include("Oldname")
      expect(frame_body(people_path, "people_results", name_email: "fresh@newmail")).not_to include("Oldname")

      get "/search/person_or_organization", params: { q: "Marisol" }
      expect(response.parsed_body).to be_present
      get "/search/person_or_organization", params: { q: "fresh@newmail" }
      expect(response.parsed_body).to be_empty
    end
  end
end
