require "rails_helper"

RSpec.describe "Profile change requests", type: :request do
  let(:owner_user) { create(:user, :with_person, email: "owner@example.com") }
  let(:person) { owner_user.person }
  let(:admin) { create(:user, :admin) }

  describe "owner submits a request" do
    include ActiveJob::TestHelper

    before { sign_in owner_user }

    it "creates the request and emails admins and the submitter" do
      expect {
        perform_enqueued_jobs do
          post profile_change_requests_path(person_id: person), params: {
            profile_change_request: { field: "primary_email", requested_value: "new@example.com" }
          }
        end
      }.to change(ProfileChangeRequest, :count).by(1)

      request = ProfileChangeRequest.last
      expect(request.person).to eq(person)
      expect(request.requested_by).to eq(owner_user)
      expect(Notification.where(kind: "profile_change_requested_fyi")).to exist
      subjects = ActionMailer::Base.deliveries.map(&:subject).join(" ")
      expect(subjects).to include("requested a change")
    end

    it "asks about a locked license and returns to the licenses card" do
      license = create(:professional_license, person: person)

      get new_profile_change_request_path(person_id: person, field: "professional_license", professional_license_id: license.id)
      expect(response.body).to include("Request a license change")

      post profile_change_requests_path(person_id: person), params: {
        profile_change_request: { field: "professional_license", professional_license_id: license.id, details: "The number is 12345" }
      }

      expect(response).to redirect_to(edit_person_path(person, anchor: "professional-licenses"))
      expect(person.profile_change_requests.last).to have_attributes(professional_license: license, details: "The number is 12345")
    end

    it "can't ask about someone else's license" do
      get new_profile_change_request_path(person_id: person, field: "professional_license", professional_license_id: create(:professional_license).id)

      expect(response).to have_http_status(:not_found)
    end

    it "submits a structured affiliation date change targeting a specific affiliation" do
      org = create(:organization, name: "Sunrise Center")
      affiliation = create(:affiliation, person: person, organization: org, type: "facilitator")

      expect {
        post profile_change_requests_path(person_id: person), params: {
          profile_change_request: {
            field: "affiliation",
            affiliation_id: affiliation.id,
            requested_value: "Start or end dates",
            proposed_end_date: "2020-06-01"
          }
        }
      }.to change(ProfileChangeRequest, :count).by(1)

      request = ProfileChangeRequest.last
      expect(request.affiliation).to eq(affiliation)
      expect(request.proposed_end_date).to eq(Date.new(2020, 6, 1))
    end

    it "offers to close the program for a Facilitator affiliation and asks why" do
      facilitator = create(:affiliation, :facilitator, person: person, organization: create(:organization, name: "Sunrise Center"))

      get new_profile_change_request_path(person_id: person, field: "affiliation", affiliation_id: facilitator.id)
      expect(response.body).to include("Close my AWBW program here")

      get new_profile_change_request_path(person_id: person, field: "affiliation", affiliation_id: facilitator.id,
                                          change: ProfileChangeRequest::AFFILIATION_CHANGE_REMOVE)
      expect(response.body).to include("Why is the program closing?", "also leaving my job at Sunrise Center")

      post profile_change_requests_path(person_id: person), params: {
        profile_change_request: { field: "affiliation", affiliation_id: facilitator.id, requested_value: ProfileChangeRequest::AFFILIATION_CHANGE_REMOVE,
                                  details: "Funding ended", leaving_job: "1", proposed_end_date: "2026-09-30" }
      }
      expect(person.profile_change_requests.last).to have_attributes(leaving_job: true, details: "Funding ended", proposed_end_date: Date.new(2026, 9, 30))
    end

    it "asks whether a new organization replaces the person's current job" do
      create(:affiliation, person: person, organization: create(:organization, name: "Sunrise Center"), start_date: 1.year.ago, end_date: nil)

      get new_profile_change_request_path(person_id: person, field: "affiliation", add: 1)

      expect(response.body).to include("Did this replace a job you left?", "Sunrise Center")
    end

    it "records which organizations the person left for a new job" do
      left = create(:organization, name: "Sunrise Center")
      create(:affiliation, person: person, organization: left, start_date: 1.year.ago, end_date: nil)
      create(:affiliation, person: person, start_date: 1.year.ago, end_date: nil)

      post profile_change_requests_path(person_id: person), params: {
        profile_change_request: { field: "affiliation", requested_value: ProfileChangeRequest::AFFILIATION_CHANGE_ADD, organization_id: create(:organization).id,
                                  proposed_title: "Therapist", left_organization_ids: [ "", left.id.to_s ] }
      }

      expect(person.profile_change_requests.last.left_organization_ids).to eq([ left.id ])
    end

    it "forbids submitting for someone else" do
      stranger = create(:person, user: nil)
      post profile_change_requests_path(person_id: stranger), params: {
        profile_change_request: { field: "affiliation", details: "not mine" }
      }
      expect(response).to redirect_to(root_path)
      expect(ProfileChangeRequest.count).to eq(0)
    end
  end

  describe "admin review actions" do
    before { sign_in admin }

    it "approves a primary email request and changes the login email immediately" do
      request = create(:profile_change_request, :primary_email, person: person, requested_value: "changed@example.com")

      post approve_profile_change_request_path(request)

      expect(request.reload).to be_resolved
      expect(request.resolution_method).to eq("approved")
      expect(person.user.reload).to have_attributes(email: "changed@example.com", confirmed_at: nil, unconfirmed_email: nil)
    end

    it "sends the approval notice to the new email for a self-submitted change" do
      request = create(:profile_change_request, :primary_email, person: person, requested_by: person.user,
                       requested_value: "changed@example.com")

      post approve_profile_change_request_path(request)

      notification = Notification.where(kind: "profile_change_reviewed", noticeable: request).last
      expect(notification.recipient_email).to eq("changed@example.com")
    end

    it "keeps the reviewer note when approving" do
      request = create(:profile_change_request, :secondary_email, person: person, requested_value: "second@example.com")

      post approve_profile_change_request_path(request), params: { reviewer_note: "Updated for you" }

      expect(request.reload.reviewer_note).to eq("Updated for you")
    end

    it "approves a type-only primary email change without sending a confirmation" do
      person.update!(email_type: "work")
      request = create(:profile_change_request, :primary_email, person: person,
                                                                requested_value: person.user.email, proposed_email_type: "personal")

      post approve_profile_change_request_path(request)

      expect(request.reload).to be_resolved
      expect(person.reload.email_type).to eq("personal")
      expect(person.user.reload.unconfirmed_email).to be_blank
    end

    it "carries the type onto the login when the primary address changes" do
      request = create(:profile_change_request, :primary_email, person: person,
                                                                requested_value: "changed@example.com", proposed_email_type: "personal")

      post approve_profile_change_request_path(request)

      expect(person.reload.email_type).to eq("personal")
      expect(person.user.reload).to have_attributes(email: "changed@example.com", confirmed_at: nil,
                                                    unconfirmed_email: nil, email_type: "personal")
    end

    it "approves a secondary email request with its type" do
      request = create(:profile_change_request, :secondary_email, person: person,
                                                                  requested_value: "second@example.com", proposed_email_type: "work")

      post approve_profile_change_request_path(request)

      expect(person.reload).to have_attributes(email_2: "second@example.com", email_2_type: "work")
    end

    it "approves a secondary email request by setting email_2" do
      request = create(:profile_change_request, :secondary_email, person: person, requested_value: "second@example.com")

      post approve_profile_change_request_path(request)

      expect(request.reload).to be_resolved
      expect(person.reload.email_2).to eq("second@example.com")
    end

    it "puts a change-requests button on the person's edit page, filtered to them" do
      create(:profile_change_request, :primary_email, person: person)

      get edit_person_path(person)

      expect(response.body).to include(ERB::Util.html_escape(profile_change_requests_path(person_id: person.id, status: "pending")))
      expect(response.body).to include("Change requests (1 pending)")
    end

    it "points the button at the latest status when nothing is pending" do
      create(:profile_change_request, :primary_email, :resolved, person: person)

      get edit_person_path(person)

      expect(response.body).to include(ERB::Util.html_escape(profile_change_requests_path(person_id: person.id, status: "resolved")))
    end

    it "leaves the button off when the person has no requests" do
      get edit_person_path(person)

      expect(response.body).not_to include("Change requests")
    end

    it "puts the change-requests link in the profile's top menu" do
      create(:profile_change_request, :primary_email, person: person)

      get person_path(person)

      expect(response.body).to include(ERB::Util.html_escape(profile_change_requests_path(person_id: person.id, status: "pending")))
      expect(response.body).to include("Change requests (1 pending)")
    end

    it "links the profile's affiliations section to the person's change request options" do
      get person_path(person, section: "affiliations"), headers: { "Turbo-Frame" => "person_affiliations_section" }

      expect(response.body).to include("Change request options")
      expect(response.body).to include(ERB::Util.html_escape(new_profile_change_request_path(person_id: person, field: "affiliation")))
    end

    it "marks a request staff filed for someone, naming whose profile it's for" do
      create(:profile_change_request, :primary_email, person: person, requested_by: admin)
      create(:profile_change_request, :secondary_email, person: person, requested_by: owner_user)

      get profile_change_requests_path(status: "pending"), headers: { "Turbo-Frame" => "profile_change_requests_results" }

      expect(response.body).to include("#{admin.full_name} for", person_path(person))
      expect(response.body.scan("fa-user-shield").size).to eq(1)
      expect(response.body).to include(owner_user.full_name)
    end

    it "previews the new address for a staff-filed primary email request" do
      create(:profile_change_request, :primary_email, person: person, requested_by: admin,
                                                     requested_value: "new@example.com")

      get profile_change_requests_path(status: "pending"), headers: { "Turbo-Frame" => "profile_change_requests_results" }

      expect(response.body).to include("An email will be sent")
      expect(response.body).to include("new@example.com")
      expect(response.body).not_to include("admin only")
    end

    it "filters the queue to staff-filed or self-submitted requests" do
      create(:profile_change_request, :primary_email, person: person, requested_by: admin, requested_value: "staff-filed@example.com")
      create(:profile_change_request, :secondary_email, person: person, requested_by: owner_user, requested_value: "self-sent@example.com")
      frame = { "Turbo-Frame" => "profile_change_requests_results" }

      get profile_change_requests_path(status: "pending", submitted_by: "staff"), headers: frame
      expect(response.body).to include("staff-filed@example.com")
      expect(response.body).not_to include("self-sent@example.com")
      expect(response.body).to include(ERB::Util.html_escape(profile_change_requests_path(status: "resolved", submitted_by: "staff")))

      get profile_change_requests_path(status: "pending", submitted_by: "person"), headers: frame
      expect(response.body).to include("self-sent@example.com")
      expect(response.body).not_to include("staff-filed@example.com")

      get profile_change_requests_path(status: "pending"), headers: frame
      expect(response.body).to include("self-sent@example.com", "staff-filed@example.com")
    end

    it "filters the queue by type" do
      affiliation = create(:affiliation, person: person, organization: create(:organization, name: "Riverside Center"))
      create(:profile_change_request, :secondary_email, person: person, requested_by: owner_user, requested_value: "typed@example.com")
      create(:profile_change_request, person: person, requested_by: owner_user, affiliation: affiliation, details: nil,
                                      requested_value: ProfileChangeRequest::AFFILIATION_CHANGE_WORK_ADDRESS,
                                      proposed_street_address: "12 Elm St", proposed_city: "Reno", proposed_state: "NV")
      create(:profile_change_request, person: person, requested_by: owner_user, details: nil,
                                      affiliation: create(:affiliation, person: person, organization: create(:organization)),
                                      requested_value: ProfileChangeRequest::AFFILIATION_CHANGE_TITLE, proposed_title: "Lead counselor")
      create(:profile_change_request, person: person, requested_by: owner_user, field: ProfileChangeRequest::NAME_FIELD,
                                      requested_value: nil, details: "Last name: Smith → Doe", status: "resolved")
      frame = { "Turbo-Frame" => "profile_change_requests_results" }
      shown = ->(type, status = "pending") {
        get profile_change_requests_path(status: status, type: type), headers: frame
        [ "typed@example.com", "12 Elm St", "Lead counselor", "Smith → Doe" ].select { |text| response.body.include?(text) }
      }

      expect(shown.call("email")).to eq([ "typed@example.com" ])
      expect(shown.call("address")).to eq([ "12 Elm St" ])
      expect(shown.call("affiliation")).to eq([ "Lead counselor" ])
      expect(shown.call("name", "resolved")).to eq([ "Smith → Doe" ])
      expect(shown.call(nil)).to eq([ "typed@example.com", "12 Elm St", "Lead counselor" ])
      expect(shown.call(nil, "all")).to eq([ "typed@example.com", "12 Elm St", "Lead counselor", "Smith → Doe" ])
      expect(response.body).to include("All <span class=\"text-gray-400\">4</span>")

      get profile_change_requests_path(status: "pending", submitted_by: "person"), headers: frame
      tab_counts = ->(group) { Nokogiri::HTML(response.body).css("nav[aria-label='#{group}'] a").map { |tab| tab.text.squish } }
      expect(tab_counts.call("Status")).to eq([ "All 4", "Pending 3", "Resolved 1", "Declined 0" ])
      expect(tab_counts.call("Submitter")).to eq([ "All 3", "Self 3", "Staff 0" ])
      expect(tab_counts.call("Type")).to eq([ "All 3", "Name 0", "Email 1", "Address 1", "Affiliation 1", "License 0", "Other 0" ])
      expect(response.body).to include(ERB::Util.html_escape(profile_change_requests_path(status: "pending", submitted_by: "person", type: "name")))
    end

    it "sends an admin on the options page back to the profile" do
      create(:affiliation, person: person, organization: create(:organization))
      create(:affiliation, person: person, organization: create(:organization))

      get new_profile_change_request_path(person_id: person, field: "affiliation")

      expect(response.body).to include("Which organization?")
      expect(response.body).to include("Back to profile", person_path(person, anchor: "affiliations"))
    end

    it "filters the queue to one person" do
      create(:profile_change_request, :primary_email, person: person, requested_value: "mine@example.com")
      create(:profile_change_request, :primary_email, requested_value: "someone-else@example.com")

      get profile_change_requests_path(status: "pending", person_id: person.id), headers: { "Turbo-Frame" => "profile_change_requests_results" }

      expect(response.body).to include("mine@example.com")
      expect(response.body).not_to include("someone-else@example.com")
      expect(response.body).to include("person_id=#{person.id}")
      page = Capybara.string(response.body)
      expect(page).to have_css("nav[aria-label='Profile']", text: person.full_name)
      expect(page).to have_css("nav[aria-label='Profile'] a[href='#{profile_change_requests_path(status: "pending")}']", text: "All")
    end

    it "filters the queue to requests about one organization" do
      org = create(:organization, name: "Hillside Shelter")
      create(:profile_change_request, :primary_email, person: person, requested_value: "unrelated@example.com")
      create(:profile_change_request, :organization_name, person: person, organization: org, requested_value: "Renamed Shelter")
      affiliation = create(:affiliation, organization: org)
      create(:profile_change_request, person: affiliation.person, affiliation: affiliation, details: "Fix my end date")
      create(:profile_change_request, requested_value: ProfileChangeRequest::AFFILIATION_CHANGE_ADD, organization: org,
                                      proposed_title: "Counselor", details: nil)

      get profile_change_requests_path(status: "pending", organization_id: org.id), headers: { "Turbo-Frame" => "profile_change_requests_results" }

      expect(response.body).to include("Renamed Shelter", "Fix my end date", "Counselor")
      expect(response.body).not_to include("unrelated@example.com")
      expect(response.body).to include("organization_id=#{org.id}")
      page = Capybara.string(response.body)
      expect(page).to have_css("nav[aria-label='Organization']", text: "Hillside Shelter")
      expect(page).to have_css("nav[aria-label='Organization'] a[href='#{profile_change_requests_path(status: "pending")}']", text: "All")
    end

    it "counts every tab group within the organization and combines it with the other filters" do
      org = create(:organization, name: "Hillside Shelter")
      create(:profile_change_request, :organization_name, person: person, organization: org, requested_by: owner_user, requested_value: "Renamed Shelter")
      create(:profile_change_request, :primary_email, person: person, requested_by: owner_user, requested_value: "unrelated@example.com")

      get profile_change_requests_path(status: "all", organization_id: org.id, submitted_by: "person", type: "affiliation"),
          headers: { "Turbo-Frame" => "profile_change_requests_results" }

      tab_counts = ->(group) { Nokogiri::HTML(response.body).css("nav[aria-label='#{group}'] a").map { |tab| tab.text.squish } }
      expect(response.body).to include("Renamed Shelter")
      expect(tab_counts.call("Status")).to eq([ "All 1", "Pending 1", "Resolved 0", "Declined 0" ])
      expect(tab_counts.call("Type")).to include("All 1", "Email 0", "Affiliation 1")
      expect(tab_counts.call("Organization")).to eq([ "All 1", "Hillside Shelter 1" ])

      get profile_change_requests_path(status: "all", organization_id: org.id), headers: { "Turbo-Frame" => "profile_change_requests_results" }
      expect(tab_counts.call("Organization")).to eq([ "All 2", "Hillside Shelter 1" ])
    end

    it "links back to the organization on its filtered queue" do
      org = create(:organization, name: "Hillside Shelter")

      get profile_change_requests_path(organization_id: org.id)

      expect(response.body).to include(edit_organization_path(org))
    end

    it "links back to the person on a filtered queue" do
      get profile_change_requests_path(person_id: person.id)

      expect(response.body).to include(edit_person_path(person))
    end

    it "offers no Approve for an organization that isn't in the portal yet" do
      create(:profile_change_request, person: person, requested_value: ProfileChangeRequest::AFFILIATION_CHANGE_ADD,
                                      proposed_organization_name: "Hillside Shelter", proposed_title: "Counselor", details: nil)

      get profile_change_requests_path(status: "pending"), headers: { "Turbo-Frame" => "profile_change_requests_results" }

      expect(response.body).to include("Hillside Shelter (not in the portal yet)")
      expect(response.body).not_to include(">Apply now<")
    end

    it "approves an organization name request by renaming the org" do
      org = create(:organization, name: "Old Name")
      create(:affiliation, person: person, organization: org, inactive: false, start_date: 1.year.ago, end_date: nil)
      request = create(:profile_change_request, :organization_name, person: person, requested_value: "New Name")

      post approve_profile_change_request_path(request)

      expect(org.reload.name).to eq("New Name")
      expect(request.reload).to be_resolved
    end

    it "approves an affiliation title change by updating the affiliation" do
      affiliation = create(:affiliation, person: person, type: "job")
      request = create(:profile_change_request, person: person, field: "affiliation",
                       requested_value: "Title or role", affiliation: affiliation,
                       proposed_title: "Lead Facilitator", details: nil)

      post approve_profile_change_request_path(request)

      expect(affiliation.reload.title).to eq("Lead Facilitator")
      expect(request.reload).to be_resolved
    end

    it "approves a work address change picked from the org's list by setting it" do
      affiliation = create(:affiliation, person: person)
      address = create(:address, addressable: affiliation.organization)
      request = create(:profile_change_request, person: person, affiliation: affiliation,
                       requested_value: ProfileChangeRequest::AFFILIATION_CHANGE_UPDATE_WORK_ADDRESS,
                       proposed_organization_address: address, details: nil)

      get profile_change_requests_path(status: "pending"), headers: { "Turbo-Frame" => "profile_change_requests_results" }
      expect(response.body).to include(ERB::Util.html_escape(address.name), ">Apply now<")

      post approve_profile_change_request_path(request)

      expect(affiliation.reload.organization_address).to eq(address)
      expect(request.reload).to be_resolved
    end

    it "approves a typed work address by adding it to the organization" do
      affiliation = create(:affiliation, person: person)
      request = create(:profile_change_request, person: person, affiliation: affiliation, details: nil,
                       requested_value: ProfileChangeRequest::AFFILIATION_CHANGE_WORK_ADDRESS,
                       proposed_street_address: "12 Elm St", proposed_city: "Reno", proposed_state: "NV", proposed_zip_code: "89501")

      expect {
        post approve_profile_change_request_path(request)
      }.to change { affiliation.organization.addresses.count }.by(1)

      expect(affiliation.reload.organization_address).to have_attributes(street_address: "12 Elm St", city: "Reno", address_type: "work",
                                                                          country: "United States", locality: "Outside CA")
      expect(request.reload).to be_resolved
    end

    it "reuses the organization's matching address when approving a typed one" do
      affiliation = create(:affiliation, person: person)
      existing = create(:address, addressable: affiliation.organization, street_address: "12 Elm Street", city: "Reno", state: "NV")
      request = create(:profile_change_request, person: person, affiliation: affiliation, details: nil,
                       requested_value: ProfileChangeRequest::AFFILIATION_CHANGE_UPDATE_WORK_ADDRESS,
                       proposed_street_address: "12 Elm St", proposed_city: "Reno", proposed_state: "NV")

      expect {
        post approve_profile_change_request_path(request)
      }.not_to change(Address, :count)

      expect(affiliation.reload.organization_address).to eq(existing)
    end

    it "reactivates an inactive matching address when approving a typed one" do
      affiliation = create(:affiliation, person: person)
      existing = create(:address, addressable: affiliation.organization, street_address: "12 Elm St", city: "Reno", state: "NV", inactive: true)
      request = create(:profile_change_request, person: person, affiliation: affiliation, details: nil,
                       requested_value: ProfileChangeRequest::AFFILIATION_CHANGE_UPDATE_WORK_ADDRESS,
                       proposed_street_address: "12 Elm St", proposed_city: "Reno", proposed_state: "NV")

      post approve_profile_change_request_path(request)

      expect(affiliation.reload.organization_address).to eq(existing)
      expect(existing.reload).not_to be_inactive
    end

    it "sets the work address on the person's other active roles at that organization too" do
      organization = create(:organization)
      facilitator = create(:affiliation, person: person, organization: organization, type: "facilitator", start_date: 1.year.ago)
      job = create(:affiliation, person: person, organization: organization, title: "Program Manager", start_date: 2.years.ago)
      ended = create(:affiliation, person: person, organization: organization, title: "Intern", start_date: 5.years.ago, end_date: 4.years.ago)
      elsewhere = create(:affiliation, person: person, title: "Volunteer", start_date: 1.year.ago)
      request = create(:profile_change_request, person: person, affiliation: facilitator, details: nil,
                       requested_value: ProfileChangeRequest::AFFILIATION_CHANGE_WORK_ADDRESS,
                       proposed_street_address: "12 Elm St", proposed_city: "Reno", proposed_state: "NV")

      post approve_profile_change_request_path(request)

      address = facilitator.reload.organization_address
      expect(address).to have_attributes(street_address: "12 Elm St")
      expect(job.reload.organization_address).to eq(address)
      expect(ended.reload.organization_address).to be_nil
      expect(elsewhere.reload.organization_address).to be_nil
    end

    it "sets the work address on an ended role that was asked about, plus the active roles at that organization" do
      organization = create(:organization)
      ended = create(:affiliation, person: person, organization: organization, title: "Intern", start_date: 5.years.ago, end_date: 4.years.ago)
      active = create(:affiliation, person: person, organization: organization, type: "facilitator", start_date: 1.year.ago)
      request = create(:profile_change_request, person: person, affiliation: ended, details: nil,
                       requested_value: ProfileChangeRequest::AFFILIATION_CHANGE_WORK_ADDRESS,
                       proposed_street_address: "12 Elm St", proposed_city: "Reno", proposed_state: "NV")

      post approve_profile_change_request_path(request)

      address = ended.reload.organization_address
      expect(address).to have_attributes(street_address: "12 Elm St")
      expect(active.reload.organization_address).to eq(address)
    end

    it "logs the new address and each role it sets to Ahoy, stamped with the change request" do
      organization = create(:organization)
      facilitator = create(:affiliation, person: person, organization: organization, type: "facilitator", start_date: 1.year.ago)
      job = create(:affiliation, person: person, organization: organization, title: "Program Manager", start_date: 2.years.ago)
      request = create(:profile_change_request, person: person, affiliation: facilitator, details: nil,
                       requested_value: ProfileChangeRequest::AFFILIATION_CHANGE_WORK_ADDRESS,
                       proposed_street_address: "12 Elm St", proposed_city: "Reno", proposed_state: "NV")
      Analytics::LifecycleBuffer.store.clear
      tracked = []
      allow_any_instance_of(Ahoy::Tracker).to receive(:track) { |_tracker, name, properties| tracked << [ name, properties ] }

      post approve_profile_change_request_path(request)

      address = facilitator.reload.organization_address
      stamped = ->(name) { tracked.select { |event_name, properties| event_name == name && properties[:profile_change_request_id] == request.id }.map { |_, properties| properties[:resource_id] } }
      expect(stamped.call("create.address")).to include(address.id)
      expect(stamped.call("update.affiliation")).to include(facilitator.id, job.id)
    end

    it "approves an add-a-new-affiliation request by creating it" do
      org = create(:organization, name: "New Org")
      request = create(:profile_change_request, person: person, field: "affiliation",
                       requested_value: "Add a new affiliation", organization: org,
                       proposed_title: "Counselor", proposed_start_date: "2026-01-01", details: nil)

      expect {
        post approve_profile_change_request_path(request)
      }.to change { person.affiliations.count }.by(1)

      expect(request.reload).to be_resolved
      expect(person.affiliations.exists?(organization: org, type: "job", title: "Counselor")).to be(true)
    end

    it "leaves an added affiliation with no proposed start undated" do
      org = create(:organization, name: "New Org")
      request = create(:profile_change_request, person: person, field: "affiliation",
                       requested_value: "Add a new affiliation", organization: org,
                       proposed_title: "Counselor", details: nil)

      post approve_profile_change_request_path(request)

      expect(person.affiliations.find_by!(organization: org, title: "Counselor").start_date).to be_nil
    end

    it "stamps the records an approval writes onto Ahoy with the change request" do
      org = create(:organization)
      request = create(:profile_change_request, person: person, field: "affiliation",
                       requested_value: "Add a new affiliation", organization: org,
                       proposed_title: "Counselor", proposed_start_date: "2026-01-01", details: nil)
      Analytics::LifecycleBuffer.store.clear
      tracked = []
      allow_any_instance_of(Ahoy::Tracker).to receive(:track) { |_tracker, name, properties| tracked << [ name, properties ] }

      post approve_profile_change_request_path(request)

      affiliation = person.affiliations.find_by!(organization: org)
      created = tracked.find { |name, properties| name == "create.affiliation" && properties[:resource_id] == affiliation.id }
      expect(created&.last).to include(profile_change_request_id: request.id)
    end

    it "responds to a turbo_stream request by replacing the row and flash" do
      request = create(:profile_change_request, person: person)

      post resolve_profile_change_request_path(request),
           headers: { "Accept" => "text/vnd.turbo-stream.html" }

      expect(response.media_type).to eq("text/vnd.turbo-stream.html")
      expect(response.body).to include("turbo-stream")
      expect(response.body).to include("profile_change_request_#{request.id}")
      expect(response.body).to include("flash_now")
    end

    it "marks a request resolved manually" do
      request = create(:profile_change_request, person: person)

      post resolve_profile_change_request_path(request)

      expect(request.reload).to be_resolved
      expect(request.resolution_method).to eq("manual")
    end

    it "declines a request" do
      request = create(:profile_change_request, person: person)

      post decline_profile_change_request_path(request)

      expect(request.reload).to be_declined
    end

    it "renders the queue shell with the results frame" do
      get profile_change_requests_path

      expect(response).to be_successful
      expect(response.body).to include("Changes requested")
      expect(response.body).to include("profile_change_requests_results")
    end

    it "renders the card up front for a highlight link, so the anchor can scroll to it" do
      request = create(:profile_change_request, person: person, details: "please fix my dates")

      get profile_change_requests_path(person_id: person.id, highlight: request.id, anchor: "profile_change_request_#{request.id}")

      expect(response.body).to include("please fix my dates")
      expect(response.body).to match(/id="profile_change_request_#{request.id}"/)
      expect(response.body).to include("ring-yellow-500")
    end

    it "points the eyebrow at the change log a highlight link came from" do
      request = create(:profile_change_request, person: person)
      activity = create(:ahoy_event, resource_type: "Person", resource_id: person.id)

      get profile_change_requests_path(person_id: person.id, highlight: request.id,
                                       return_to: "activities", return_activity: activity.id)

      expect(response.body).to include(CGI.escapeHTML(
        admin_activities_events_path(resource_type: "Person", resource_id: person.id)
      ))
      expect(response.body).to include("Activity log")
    end

    it "lists requests in the results frame" do
      create(:profile_change_request, person: person, details: "please fix my dates")

      get profile_change_requests_path, headers: { "Turbo-Frame" => "profile_change_requests_results" }

      expect(response).to be_successful
      expect(response.body).to include("profile_change_requests_results")
      expect(response.body).to include("please fix my dates")
    end

    it "counts each status in the toggle strip" do
      create(:profile_change_request, person: person)
      create(:profile_change_request, person: person, status: "declined")

      get profile_change_requests_path, headers: { "Turbo-Frame" => "profile_change_requests_results" }

      expect(response.body).to match(/Pending\s*<span[^>]*>1</)
      expect(response.body).to match(/Declined\s*<span[^>]*>1</)
      expect(response.body).to match(/Resolved\s*<span[^>]*>0</)
    end

    describe "a new job that replaces the old one" do
      let(:old_org) { create(:organization, name: "Old Shelter") }
      let(:new_org) { create(:organization, name: "New Clinic") }
      let!(:old_job) { create(:affiliation, person: person, organization: old_org, title: "Counselor", start_date: 2.years.ago, end_date: nil) }
      let!(:old_facilitator) { create(:affiliation, :facilitator, person: person, organization: old_org, start_date: 2.years.ago, end_date: nil) }
      let!(:other_job) { create(:affiliation, person: person, organization: create(:organization, name: "Weekend Center"), title: "Volunteer", start_date: 1.year.ago, end_date: nil) }
      let(:request) do
        create(:profile_change_request, person: person, requested_value: ProfileChangeRequest::AFFILIATION_CHANGE_ADD, details: nil,
                                        organization: new_org, proposed_title: "Therapist", proposed_start_date: Date.new(2026, 9, 1), left_organization_ids: [ old_org.id ])
      end

      it "shows what approving ends and defaults to carrying the facilitator role over" do
        request
        get profile_change_requests_path(status: "pending"), headers: { "Turbo-Frame" => "profile_change_requests_results" }

        expect(response.body).to include("Approving ends", "Counselor @ Old Shelter", "Facilitator @ Old Shelter")
        expect(response.body).not_to include("Volunteer @ Weekend Center")
        expect(response.body).to match(/<input[^>]*checked="checked"[^>]*name="confer_facilitator"|<input[^>]*name="confer_facilitator"[^>]*checked="checked"/)
      end

      it "ends only the organization they left, the day before the new job, and adds a Facilitator row" do
        post approve_profile_change_request_path(request), params: { confer_facilitator: "1" }

        expect(old_job.reload.end_date).to eq(Date.new(2026, 8, 31))
        expect(old_facilitator.reload.end_date).to eq(Date.new(2026, 8, 31))
        expect(other_job.reload.end_date).to be_nil
        expect(person.affiliations.where(organization: new_org).map { |a| [ a.display_title, a.start_date ] })
          .to contain_exactly([ "Therapist", Date.new(2026, 9, 1) ], [ "Facilitator", Date.new(2026, 9, 1) ])
        expect(request.reload).to be_resolved
      end

      it "starts the new job the day after the old one ends when no start is proposed" do
        request.update!(proposed_start_date: nil)

        travel_to Time.zone.local(2026, 10, 5, 12) do
          post approve_profile_change_request_path(request), params: { confer_facilitator: "0" }
        end

        expect(old_job.reload.end_date).to eq(Date.new(2026, 10, 4))
        expect(person.affiliations.find_by!(organization: new_org, title: "Therapist").start_date).to eq(Date.new(2026, 10, 5))
      end

      it "adds only the job when the admin unchecks the facilitator box" do
        post approve_profile_change_request_path(request), params: { confer_facilitator: "0" }

        expect(person.affiliations.where(organization: new_org).map(&:display_title)).to eq([ "Therapist" ])
      end

      it "leaves other organizations alone when the person didn't leave a job" do
        request.update!(left_organization_ids: [])

        post approve_profile_change_request_path(request)

        expect(old_job.reload.end_date).to be_nil
        expect(old_facilitator.reload.end_date).to be_nil
      end
    end

    describe "closing a program" do
      let(:org) { create(:organization, name: "Hillside Shelter") }
      let!(:facilitator) { create(:affiliation, :facilitator, person: person, organization: org, start_date: 2.years.ago, end_date: nil) }
      let!(:job) { create(:affiliation, person: person, organization: org, title: "Counselor", start_date: 2.years.ago, end_date: nil) }

      def close_request(**attrs)
        create(:profile_change_request, person: person, affiliation: facilitator, requested_value: ProfileChangeRequest::AFFILIATION_CHANGE_REMOVE,
                                        details: "Our grant funding ended.", proposed_end_date: Date.new(2026, 9, 30), **attrs)
      end

      it "ends the Facilitator row as of the last day and records why" do
        post approve_profile_change_request_path(close_request)

        expect(facilitator.reload.end_date).to eq(Date.new(2026, 9, 30))
        expect(facilitator.comments.last.body).to include("Our grant funding ended.")
        expect(job.reload.end_date).to be_nil
      end

      it "ends their job there too when they're leaving it" do
        post approve_profile_change_request_path(close_request(leaving_job: true))

        expect(job.reload.end_date).to eq(Date.new(2026, 9, 30))
      end
    end
  end

  describe "editing and de-duplicating a pending request" do
    before { sign_in owner_user }

    it "opens the existing pending request instead of creating a duplicate (single-target field)" do
      existing = create(:profile_change_request, :primary_email, person: person)

      get new_profile_change_request_path(person_id: person, field: "primary_email")

      expect(response).to redirect_to(edit_profile_change_request_path(existing))
    end

    it "lets the owner update their pending request" do
      request = create(:profile_change_request, person: person, field: "affiliation", details: "old")

      patch profile_change_request_path(request), params: {
        profile_change_request: { details: "new details" }
      }

      expect(request.reload.details).to eq("new details")
    end

    it "rejects a second pending request for the same target" do
      create(:profile_change_request, :primary_email, person: person)

      second = build(:profile_change_request, :primary_email, person: person)
      expect(second).not_to be_valid
    end
  end

  describe "review notifications and guards" do
    include ActiveJob::TestHelper
    before { sign_in admin }

    it "notifies the requester when a request is declined" do
      request = create(:profile_change_request, person: person, requested_by: owner_user)

      perform_enqueued_jobs do
        post decline_profile_change_request_path(request), params: { reviewer_note: "Not enough detail" }
      end

      expect(request.reload.reviewer_note).to eq("Not enough detail")
      expect(Notification.where(kind: "profile_change_reviewed")).to exist
    end

    it "does not overwrite an email already in use by another account" do
      create(:user, email: "taken@example.com")
      request = create(:profile_change_request, :primary_email, person: person, requested_value: "taken@example.com")

      post approve_profile_change_request_path(request)

      expect(request.reload).to be_pending
      expect(person.user.reload.email).not_to eq("taken@example.com")
      expect(person.user.reload.unconfirmed_email).to be_blank
    end

    it "resolves without re-sending when the email already matches" do
      request = create(:profile_change_request, :primary_email, person: person, requested_value: "already@example.com")
      person.user.update_column(:email, "already@example.com")

      post approve_profile_change_request_path(request)

      expect(request.reload).to be_resolved
    end
  end

  describe "authorization" do
    it "forbids a non-admin from approving" do
      request = create(:profile_change_request, :primary_email, person: person)
      sign_in owner_user

      post approve_profile_change_request_path(request)

      expect(response).to redirect_to(root_path)
      expect(request.reload).to be_pending
    end
  end
end
