require "rails_helper"

RSpec.describe "FormSubmissions", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:submission) { create(:form_submission) }

  describe "GET /form_submissions" do
    context "as an admin" do
      before { sign_in admin }

      # The rows load lazily inside the results Turbo frame.
      let(:frame_headers) { { "Turbo-Frame" => "form_submissions_results" } }

      it "renders the filterable index shell" do
        get form_submissions_path

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Submissions")
      end

      it "offers a Clear filters link to the unfiltered index when a filter is active" do
        form = create(:form)
        get form_submissions_path(form_id: form.id)

        expect(response.body).to include("Clear filters")
        expect(response.body).to include(%(href="#{form_submissions_path}"))
      end

      it "omits the Clear filters link when no filter is active" do
        get form_submissions_path

        expect(response.body).not_to include("Clear filters")
      end

      it "lists a person's submissions and links each to its detail page" do
        person = create(:person, first_name: "Priya", last_name: "Patel")
        other = create(:person)
        mine = create(:form_submission, person: person)
        theirs = create(:form_submission, person: other)

        get form_submissions_path(person_id: person.id), headers: frame_headers

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(form_submission_path(mine))
        expect(response.body).not_to include(form_submission_path(theirs))
      end

      it "badges a callout-collected submission by its submitted time" do
        submission = create(:form_submission)
        submission.record_callout_collection!(create(:registration_ticket_callout))

        get form_submissions_path, headers: frame_headers

        expect(response.body).to include("Submitted via a ticket callout")
      end

      it "filters by form" do
        wanted = create(:form, name: "Volunteer interest")
        other = create(:form, name: "Something else")
        mine = create(:form_submission, form: wanted)
        theirs = create(:form_submission, form: other)

        get form_submissions_path(form_id: wanted.id), headers: frame_headers

        expect(response.body).to include(form_submission_path(mine))
        expect(response.body).not_to include(form_submission_path(theirs))
      end

      it "filters by role" do
        registration = create(:form_submission, role: "registration")
        scholarship = create(:form_submission, role: "scholarship")

        get form_submissions_path(role: "registration"), headers: frame_headers

        expect(response.body).to include(form_submission_path(registration))
        expect(response.body).not_to include(form_submission_path(scholarship))
      end

      it "filters by event" do
        event = create(:event)
        here = create(:form_submission, event: event)
        elsewhere = create(:form_submission, event: create(:event))

        get form_submissions_path(event_id: event.id), headers: frame_headers

        expect(response.body).to include(form_submission_path(here))
        expect(response.body).not_to include(form_submission_path(elsewhere))
      end

      it "links a bulk payment submission to its event's bulk payments row" do
        event = create(:event)
        bulk = create(:form_submission, role: "bulk_payment", event: event)
        registration = create(:form_submission, role: "registration", event: event)

        get form_submissions_path(event_id: event.id), headers: frame_headers

        expect(response.body).to include(bulk_payments_event_path(event))
        expect(response.body).to include("highlight=#{bulk.id}")
        expect(response.body).to include("return_to=bulk_payments_index")
        expect(response.body).not_to include("highlight=#{registration.id}")
      end

      it "filters by submission date range" do
        old = create(:form_submission, created_at: 1.year.ago)
        recent = create(:form_submission, created_at: Date.current)

        get form_submissions_path(start_date: 1.week.ago.to_date.iso8601), headers: frame_headers

        expect(response.body).to include(form_submission_path(recent))
        expect(response.body).not_to include(form_submission_path(old))
      end

      it "filters by the organization linked directly to the submission" do
        organization = create(:organization)
        linked = create(:form_submission)
        other = create(:form_submission)
        linked.link_organization!(organization.id)

        get form_submissions_path(organization_id: organization.id), headers: frame_headers

        expect(response.body).to include(form_submission_path(linked))
        expect(response.body).not_to include(form_submission_path(other))
      end

      # The results-card footer sends form_field_id, so its "View N submissions"
      # count matches the list it opens.
      it "filters to the submissions that answered one question" do
        form = create(:form)
        field = create(:form_field, form: form, name: "Phone")
        answered = create(:form_submission, form: form)
        skipped = create(:form_submission, form: form)
        create(:form_answer, form_submission: answered, form_field: field, submitted_answer: "(555) 111-2222")
        create(:form_answer, form_submission: skipped, form_field: field, submitted_answer: "")

        get form_submissions_path(form_id: form.id, form_field_id: field.id), headers: frame_headers

        expect(response.body).to include(form_submission_path(answered))
        expect(response.body).not_to include(form_submission_path(skipped))
      end

      it "filters to the submissions that answered one per-resource copy of a fanned-out question" do
        form = create(:form)
        clarity = create(:form_field, form: form, name: "How clear was", answer_type: :single_select_radio)
        masks = create(:resource, title: "Masks")
        collage = create(:resource, title: "Collage")
        create(:form_field_resource, form_field: clarity, resource: masks)
        create(:form_field_resource, form_field: clarity, resource: collage)
        answered = create(:form_submission, form: form)
        other_copy = create(:form_submission, form: form)
        create(:form_answer, form_submission: answered, form_field: nil,
               question_name_when_answered: "How clear was Masks", submitted_answer: "Very clear")
        create(:form_answer, form_submission: other_copy, form_field: nil,
               question_name_when_answered: "How clear was Collage", submitted_answer: "Very clear")

        get form_submissions_path(form_id: form.id, form_field_id: clarity.id, question: "How clear was Masks"), headers: frame_headers

        expect(response.body).to include(form_submission_path(answered))
        expect(response.body).not_to include(form_submission_path(other_copy))
      end

      it "carries the new filters back through each View link" do
        event = create(:event)
        submission = create(:form_submission, event: event, role: "registration")

        get form_submissions_path(event_id: event.id, role: "registration"), headers: frame_headers

        expect(response.body).to include(
          CGI.escapeHTML(form_submission_path(submission, return_to: "form_submissions",
                                              event_id: event.id, role: "registration"))
        )
      end

      it "breaks the View link out of the results frame" do
        create(:form_submission)
        get form_submissions_path, headers: frame_headers
        expect(response.body).to include('data-turbo-frame="_top"')
      end

      it "shows a Forms eyebrow anchored to the form when arriving from the forms index" do
        form = create(:form, name: "Volunteer interest")
        get form_submissions_path(form_id: form.id, return_to: "forms")

        expect(response.body).to include(CGI.escapeHTML(forms_path(anchor: "form_#{form.id}")))
      end

      it "shows the form page subnav with Submissions active when filtered to a single form" do
        form = create(:form, name: "Volunteer interest")
        get form_submissions_path(form_id: form.id)

        nav = Nokogiri::HTML(response.body).at_css("nav[aria-label='Form pages']")
        expect(nav).to be_present
        expect(nav.css("a").map { |a| a["href"] }).to include(results_form_path(form), edit_form_path(form))
        expect(nav.at_css("[aria-current='page']")&.text&.strip).to eq("Submissions")
      end

      it "omits the form page subnav when several forms are selected" do
        one = create(:form, name: "One")
        two = create(:form, name: "Two")
        get form_submissions_path(form_id: [ one.id, two.id ])

        expect(response.body).not_to include("aria-label=\"Form pages\"")
      end

      # TomSelect reads this prompt off the select's own `placeholder` attribute,
      # so the attribute is what the enhanced control renders from.
      it "tells TomSelect what to show while no form is selected" do
        get form_submissions_path

        expect(Capybara.string(response.body)).to have_css('select[name="form_id[]"][placeholder="All forms"]')
      end

      it "keeps the forms origin on the filter form so changing the filter doesn't lose it" do
        form = create(:form, name: "Volunteer interest")
        get form_submissions_path(form_id: form.id, return_to: "forms")

        expect(response.body).to include('name="return_to"')
        expect(response.body).to include('value="forms"')
      end

      it "each View link carries the origin so the Forms eyebrow survives the round trip" do
        form = create(:form, name: "Volunteer interest")
        submission = create(:form_submission, form: form)

        get form_submissions_path(form_id: form.id, return_to: "forms"), headers: frame_headers

        expect(response.body).to include(
          CGI.escapeHTML(form_submission_path(submission, return_to: "form_submissions", origin: "forms",
                                              form_id: form.id))
        )
      end

      it "each View link carries the form filter so the trip back keeps it" do
        form = create(:form, name: "Volunteer interest")
        submission = create(:form_submission, form: form)

        get form_submissions_path(form_id: form.id), headers: frame_headers

        expect(response.body).to include(
          CGI.escapeHTML(form_submission_path(submission, return_to: "form_submissions", form_id: form.id))
        )
      end

      it "each View link carries a return_to back to the person's index" do
        person = create(:person)
        submission = create(:form_submission, person: person)

        get form_submissions_path(person_id: person.id), headers: frame_headers

        expect(response.body).to include(
          CGI.escapeHTML(form_submission_path(submission, return_to: "form_submissions", person_id: person.id))
        )
      end

      it "shows the submitted organization with whether it is linked to the submission" do
        submission = create(:form_submission)
        org_field = create(:form_field, form: submission.form, name: "Organization name",
                           field_identifier: "organization_name")
        create(:form_answer, form_submission: submission, form_field: org_field,
               submitted_answer: "Harbor Family Shelter")

        get form_submissions_path, headers: frame_headers
        expect(response.body).to include("Harbor Family Shelter")
        expect(response.body).to include("Pending")

        # A matching affiliation the person holds does not mark it linked — only a
        # direct link made in the editor does, so it stays Pending (the queue).
        organization = create(:organization, name: "Harbor Family Shelter")
        create(:affiliation, person: submission.person, organization: organization)
        get form_submissions_path, headers: frame_headers
        expect(response.body).to include("Pending")

        submission.link_organization!(organization.id)
        get form_submissions_path, headers: frame_headers
        # Once linked, the org shows as its own chip (linking to the org) — no
        # "Pending", matching the registrants roster.
        expect(response.body).not_to include("Pending")
        expect(response.body).to include(CGI.escapeHTML(organization_path(organization)))
      end

      it "shows a None chip linking to the editor when no organization was submitted" do
        submission = create(:form_submission)

        get form_submissions_path, headers: frame_headers

        expect(response.body).to include("None")
        expect(response.body).to include(CGI.escapeHTML(link_organization_form_submission_path(submission, return_to: "form_submissions")))
      end

      it "shows the linked org as a chip even when no org was submitted, instead of None" do
        submission = create(:form_submission)
        organization = create(:organization, name: "Harbor Family Shelter")
        submission.link_organization!(organization.id)

        get form_submissions_path, headers: frame_headers

        expect(response.body).to include("Harbor Family Shelter")
        expect(response.body).to include(CGI.escapeHTML(organization_path(organization)))
      end

      it "offers column toggles and hides the user account column by default" do
        create(:form_submission)

        get form_submissions_path, headers: frame_headers

        expect(response.body).to include('data-column-toggle-group-value="user_account"')
        expect(response.body).to include('data-column-toggle-col="role"')
        expect(response.body).to include('data-column-toggle-col="event"')
        expect(response.body).to include('data-column-toggle-col="submitted"')
        # User account column starts hidden.
        expect(response.body).to include('class="px-4 py-3 hidden" data-column-toggle-col="user_account"')
      end

      it "highlights the submission row matching the highlight param" do
        submission = create(:form_submission)

        get form_submissions_path(highlight: submission.id), headers: frame_headers

        expect(response.body).to include(%(id="form-submission-row-#{submission.id}"))
        expect(response.body).to include("ring-yellow-500")
      end

      it "filters by person name via the search box" do
        person = create(:person, user: nil, first_name: "Priya", last_name: "Patel")
        mine = create(:form_submission, person: person)
        theirs = create(:form_submission)

        get form_submissions_path(search: "Priya"), headers: frame_headers

        expect(response.body).to include(form_submission_path(mine))
        expect(response.body).not_to include(form_submission_path(theirs))
      end

      it "filters agreement submissions across forms with the scenario filter" do
        reinstatement = create(:form_submission, form: create(:form, role: "reinstatement"))
        on_demand = create(:form_submission, role: "public", form: create(:form, role: "registration"))
        plain = create(:form_submission)

        get form_submissions_path(scenario: "any"), headers: frame_headers
        expect(response.body).to include(form_submission_path(reinstatement), form_submission_path(on_demand))
        expect(response.body).not_to include(form_submission_path(plain))

        get form_submissions_path(scenario: "reinstatement"), headers: frame_headers
        expect(response.body).to include(form_submission_path(reinstatement))
        expect(response.body).not_to include(form_submission_path(on_demand))
      end

      it "filters by submitted date range" do
        old = create(:form_submission, created_at: Date.new(2026, 1, 10))
        recent = create(:form_submission, created_at: Date.new(2026, 8, 10))

        get form_submissions_path(start_date: "2026-06-01", end_date: "2026-08-31"), headers: frame_headers

        expect(response.body).to include(form_submission_path(recent))
        expect(response.body).not_to include(form_submission_path(old))
      end

      it "shows the person's account status with an invite or create-user action" do
        no_account = create(:form_submission, person: create(:person, user: nil))
        with_account = create(:form_submission, person: create(:person, :without_access))
        with_account.person.user.update_columns(confirmed_at: nil, welcome_instructions_sent_at: nil)

        get form_submissions_path, headers: frame_headers

        expect(response.body).to include(new_user_path(person_id: no_account.person_id))
        expect(response.body).to include(
          CGI.escapeHTML(send_invite_user_path(with_account.person.user,
                                               return_to: "form_submission",
                                               form_submission_id: with_account.id))
        )
      end
    end

    context "as a non-admin" do
      before { sign_in create(:user) }

      it "redirects away" do
        get form_submissions_path

        expect(response).to redirect_to(root_path)
      end
    end
  end

  describe "GET /form_submissions/:id" do
    context "as an admin" do
      before { sign_in admin }

      it "renders the submission" do
        field = create(:form_field, form: submission.form, name: "Organization")
        create(:form_answer, form_submission: submission, form_field: field, submitted_answer: "AWBW")

        get form_submission_path(submission)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Organization")
        expect(response.body).to include("AWBW")
      end

      it "lists a fanned-out question's answer for each resource" do
        field = create(:form_field, form: submission.form, name: "Was it clear for", answer_type: :single_select_radio)
        create(:form_field_resource, form_field: field, resource: create(:resource, title: "Triple Focus"))
        create(:form_field_resource, form_field: field, resource: create(:resource, title: "Listening Is Art"))
        submission.persist_answer(field, { field.fanned_resources.first.id.to_s => "Yes" })

        get form_submission_path(submission)

        expect(response.body).to include("Was it clear for Triple Focus", "Was it clear for Listening Is Art")
        expect(response.body).to include("Yes")
      end

      it "shows a back link to the form submissions index, highlighting the row, when arriving from it" do
        get form_submission_path(submission, return_to: "form_submissions", person_id: submission.person_id)

        expect(response.body).to include(
          CGI.escapeHTML(form_submissions_path(person_id: submission.person_id, highlight: submission.id,
                                               anchor: "form-submission-row-#{submission.id}"))
        )
        expect(response.body).to include("Back to form submissions")
      end

      it "carries the form filter back when arriving from the form-filtered index" do
        get form_submission_path(submission, return_to: "form_submissions", form_id: submission.form_id)

        expect(response.body).to include(
          CGI.escapeHTML(form_submissions_path(form_id: submission.form_id))
        )
      end

      it "hands the index back its own origin so the Forms eyebrow is restored" do
        get form_submission_path(submission, return_to: "form_submissions", origin: "forms",
                                 form_id: submission.form_id)

        expect(response.body).to include(
          CGI.escapeHTML(form_submissions_path(form_id: submission.form_id, return_to: "forms",
                                               highlight: submission.id, anchor: "form-submission-row-#{submission.id}"))
        )
      end

      it "shows an admin-only Created by when someone else filled in the submission" do
        creator = create(:user, email: "staff-filer@example.com", person: create(:person))
        submission.update_columns(created_by_id: creator.id)

        get form_submission_path(submission)

        expect(response.body).to include("Created by", "staff-filer@example.com")
      end

      it "omits Submitted by and Created by on an anonymous submission with no name and email" do
        anonymous = create(:form_submission, form: create(:form, anonymous: true), person: nil)
        anonymous.update_columns(created_by_id: create(:user, person: create(:person)).id)

        get form_submission_path(anonymous)

        expect(response.body).not_to include("Submitted by", "Created by")
      end

      it "omits Created by when the submitter filled it in themselves" do
        creator = create(:user, person: submission.person)
        submission.update_columns(created_by_id: creator.id)

        get form_submission_path(submission)

        expect(response.body).not_to include("Created by")
      end

      it "resolves the sector/age-group ids stored behind the professional fields to names" do
        sector = create(:sector, :published, name: "Mental Health")
        sector_field = create(:form_field, form: submission.form, name: "Additional sectors",
                              answer_type: :multi_select_checkbox, field_identifier: "additional_sectors")
        create(:form_answer, form_submission: submission, form_field: sector_field,
               submitted_answer: "#{sector.id}, Other: Equine therapy")

        get form_submission_path(submission)

        # The stored ids resolve to names; the free-text "Other:" answer passes through.
        expect(response.body).to include("Mental Health, Other: Equine therapy")
        expect(response.body).not_to match(/>\s*#{sector.id},/)
      end
    end

    context "processing panel for agreement scenario forms" do
      before { sign_in admin }
      # The request runs in the user's (Pacific) zone while these assertions run
      # in the default UTC zone; freeze to midday UTC so both land on the same
      # calendar date and the submission-derived dates don't drift by a day.
      before { travel_to Time.current.midday }

      let(:form) { create(:form, role: "reinstatement", name: "Collaboration agreement (reinstatement)") }
      let(:person) { create(:person, user: nil) }
      let(:submission) { create(:form_submission, form: form, person: person) }

      it "is absent on a submission without an agreement scenario" do
        plain = create(:form_submission)

        get form_submission_path(plain)

        expect(response.body).not_to include("Processing")
      end

      it "groups affiliations by organization, the submitted one first, each active, then undated, then ended" do
        org_field = create(:form_field, form: form, name: "Organization name", field_identifier: "organization_name")
        create(:form_answer, form_submission: submission, form_field: org_field, submitted_answer: "Harbor Family Shelter")
        harbor = create(:organization, name: "Harbor Family Shelter")
        create(:affiliation, person: person, organization: create(:organization, name: "Bayview Center"), type: "job",
                             title: "Ended elsewhere", start_date: Date.new(2019, 5, 1), end_date: Date.new(2020, 6, 30))
        create(:affiliation, person: person, organization: create(:organization, name: "Northside Services"), type: "job",
                             title: "Open elsewhere")
        create(:affiliation, person: person, organization: harbor, type: "job", title: "Ended here",
                             start_date: Date.new(2021, 3, 1), end_date: Date.new(2023, 1, 1))
        create(:affiliation, person: person, organization: harbor, type: "job", title: "Undated here")
        create(:affiliation, person: person, organization: harbor, type: "job", title: "Active here", start_date: Date.new(2024, 1, 1))

        get form_submission_path(submission)

        order = [ "Active here", "Undated here", "Ended here", "Open elsewhere", "Ended elsewhere" ]
        expect(order.map { |title| response.body.index(title) }).to eq(order.map { |title| response.body.index(title) }.sort)
      end

      it "flags a login that can't sign in, linking to it" do
        user = create(:user, :locked, inactive: true)
        person.update!(user: user)

        get form_submission_path(submission)

        expect(response.body).to include("Their login is deactivated and locked")
        expect(response.body).to include(CGI.escapeHTML(user_path(user, return_to: "form_submission", form_submission_id: submission.id)))
      end

      it "doesn't flag a login that can sign in" do
        person.update!(user: create(:user))

        get form_submission_path(submission)

        expect(response.body).not_to include("Their login is")
      end

      it "shows the scenario, submitted organization, affiliations, and account status" do
        org_field = create(:form_field, form: form, name: "Organization name", field_identifier: "organization_name")
        create(:form_answer, form_submission: submission, form_field: org_field, submitted_answer: "New Org")
        create(:affiliation, person: person, organization: create(:organization, name: "Old Org"))

        get form_submission_path(submission)

        expect(response.body).to include("Reinstatement agreement", "Returning facilitator")
        expect(response.body).to include("New Org")
        expect(response.body).to include("Old Org")
        expect(response.body).to include(new_user_path(person_id: person.id))
        expect(response.body).to include(
          CGI.escapeHTML(edit_person_path(person, return_to: "form_submission",
                                          form_submission_id: submission.id, anchor: "affiliations"))
        )
      end
    end

    context "organization linking for a submission" do
      let(:form) { create(:form, role: "reinstatement", name: "Collaboration agreement (reinstatement)") }
      let(:person) { create(:person, user: nil) }
      let(:submission) { create(:form_submission, form: form, person: person) }

      def add_answer(identifier, value)
        field = form.form_fields.find_by(field_identifier: identifier) ||
                create(:form_field, form: form, field_identifier: identifier)
        create(:form_answer, form_submission: submission, form_field: field, submitted_answer: value)
      end

      before { sign_in admin }
      # The request runs in the user's (Pacific) zone while these assertions run
      # in the default UTC zone; freeze to midday UTC so both land on the same
      # calendar date and the submission-derived dates don't drift by a day.
      before { travel_to Time.current.midday }

      describe "GET /form_submissions/:id/link_organization" do
        it "eyebrows back to the index with the row highlighted when arriving from it" do
          get link_organization_form_submission_path(submission, return_to: "form_submissions")

          expect(response.body).to include("Back to form submissions")
          expect(response.body).to include(
            CGI.escapeHTML(form_submissions_path(highlight: submission.id, anchor: "form-submission-row-#{submission.id}"))
          )
        end

        it "offers a create-and-link row for a submitted org that isn't in the database" do
          add_answer("organization_name", "Lakeside Community College")
          add_answer("organization_position", "Counselor")

          get link_organization_form_submission_path(submission)

          expect(response.body).to include("Lakeside Community College")
          expect(response.body).to include("Create org and link")
          expect(response.body).to include("Pending")
          expect(response.body).to include(CGI.escapeHTML(create_organization_form_submission_path(submission)))
        end

        it "shows the matched organization for the registration-org link this submission is pinned to" do
          add_answer("organization_name", "Harbor Family Shelter")
          organization = create(:organization, name: "Harbor Family Shelter")
          registration = create(:event_registration, registrant: person)
          create(:event_registration_organization, event_registration: registration,
                 organization: organization, form_submission: submission)

          get link_organization_form_submission_path(submission)

          expect(response.body).to include(CGI.escapeHTML("Edit #{person.first_name}'s affiliations"))
          expect(response.body).not_to include("linked to this submission or their registration yet")
        end

        # The standalone-form twin of the registration editor's stored autofill note,
        # read back from the submission's stamped audit events.
        it "notes what the submission filled on the linked organization" do
          add_answer("organization_name", "Harbor Family Shelter")
          organization = create(:organization, name: "Harbor Family Shelter")
          submission.link_organization!(organization.id)
          create(:ahoy_event, name: "update.organization", properties: {
            "resource_type" => "Organization", "resource_id" => organization.id, "form_submission_id" => submission.id,
            "changes" => { "website_url" => { "before" => nil, "after" => "harbor.example.org" } }
          })

          get link_organization_form_submission_path(submission)

          expect(response.body).to include("Changed on this organization by this submission")
          expect(response.body).to include("harbor.example.org")
        end

        it "does not treat a name-matching affiliation as a link" do
          add_answer("organization_name", "Harbor Family Shelter")
          create(:affiliation, person: person, organization: create(:organization, name: "Harbor Family Shelter"))

          get link_organization_form_submission_path(submission)

          expect(response.body).to include("linked to this submission or their registration yet")
          expect(response.body).not_to include(CGI.escapeHTML("Edit #{person.first_name}'s affiliations"))
        end

        it "leaves the already-linked org out of the suggested matches" do
          add_answer("organization_name", "Harbor Family Shelter")
          matched = create(:organization, name: "Harbor Family Shelter")
          other = create(:organization, name: "Harbor Family Shelter East")
          create(:event_registration_organization, organization: matched, form_submission: submission,
                 event_registration: create(:event_registration, registrant: person))

          get link_organization_form_submission_path(submission)

          suggested_input = ->(org) { %(name="organization_id" id="organization_id" value="#{org.id}") }
          expect(response.body).to include("Suggested matches")
          expect(response.body).to include(suggested_input.call(other))
          expect(response.body).not_to include(suggested_input.call(matched))
        end
      end

      describe "POST /form_submissions/:id/select_organization" do
        it "redirects with an alert when submitted without choosing an organization" do
          post select_organization_form_submission_path(submission, organization_id: "")

          expect(response).to redirect_to(link_organization_form_submission_path(submission))
          expect(flash[:alert]).to be_present
        end

        it "creates the job affiliation and a Facilitator affiliation dated to the submission" do
          add_answer("organization_name", "Harbor Family Shelter")
          add_answer("organization_position", "Counselor")
          organization = create(:organization, name: "Harbor Family Shelter")

          post select_organization_form_submission_path(submission, organization_id: organization.id)

          titles = person.affiliations.where(organization: organization).map { |a| [ a.display_title, a.start_date ] }
          expect(titles).to contain_exactly([ "Counselor", nil ], [ "Facilitator", submission.created_at.to_date ])
          expect(response).to redirect_to(link_organization_form_submission_path(submission))
        end

        it "attributes the org and affiliation writes to the submission, so its changes audit finds them" do
          add_answer("organization_name", "Harbor Family Shelter")
          add_answer("organization_website", "harbor.example.org")
          organization = create(:organization, name: "Harbor Family Shelter", website_url: nil)
          tracked = []
          allow_any_instance_of(Ahoy::Tracker).to receive(:track) { |_tracker, name, props| tracked << [ name, props ] }

          post select_organization_form_submission_path(submission, organization_id: organization.id)

          written = tracked.select { |name, _| name.in?(%w[update.organization create.affiliation]) }
          expect(written.map(&:first)).to include("update.organization", "create.affiliation")
          expect(written.map { |_name, props| props[:form_submission_id] }.uniq).to eq([ submission.id ])
        end

        it "creates only the job affiliation for a form without an agreement role" do
          plain_form = create(:form)
          plain = create(:form_submission, form: plain_form, person: person)
          field = create(:form_field, form: plain_form, field_identifier: "organization_position")
          create(:form_answer, form_submission: plain, form_field: field, submitted_answer: "Volunteer")
          organization = create(:organization)

          post select_organization_form_submission_path(plain, organization_id: organization.id)

          expect(person.affiliations.where(organization: organization).map(&:display_title)).to eq([ "Volunteer" ])
        end

        it "records the explicit link so a resolved name mismatch still reads as linked" do
          add_answer("organization_name", "Acme Inc")
          organization = create(:organization, name: "Acme Corporation")

          post select_organization_form_submission_path(submission, organization_id: organization.id)

          expect(submission.reload.linked_organization_ids).to eq([ organization.id ])

          get link_organization_form_submission_path(submission)
          expect(response.body).to include("Acme Corporation")
          expect(response.body).not_to include("No organization linked")
        end

        it "re-points the person's affiliation at the submitted address and names it in the warning" do
          add_answer("organization_name", "Harbor Family Shelter")
          add_answer("organization_street", "1 Main St")
          add_answer("organization_city", "Austin")
          add_answer("organization_state", "TX")
          organization = create(:organization, name: "Harbor Family Shelter")
          dallas = create(:address, addressable: organization, street_address: "9 Elm St", city: "Dallas", state: "TX", zip_code: "75201", primary: true)
          job = create(:affiliation, person: person, organization: organization, type: "job", title: "Counselor", organization_address: dallas)

          post select_organization_form_submission_path(submission, organization_id: organization.id)

          expect(job.reload.organization_address).to have_attributes(street_address: "1 Main St", city: "Austin")
          expect(flash[:warning]).to include("Counselor affiliation address", "was “9 Elm St, Dallas, TX 75201”", "Primary work address")
        end

        it "lists the link's changes on the submission's changes page, marked as from linking" do
          add_answer("organization_name", "Harbor Family Shelter")
          add_answer("organization_website", "new.example.org")
          add_answer("organization_street", "1 Main St")
          add_answer("organization_city", "Austin")
          add_answer("organization_state", "TX")
          organization = create(:organization, name: "Harbor Family Shelter", website_url: "old.example.org")
          dallas = create(:address, addressable: organization, street_address: "9 Elm St", city: "Dallas", state: "TX",
                                    zip_code: "75201", primary: true)
          create(:affiliation, person: person, organization: organization, type: "facilitator", organization_address: dallas)
          # The request spec client reads as a bot, which Ahoy skips by default.
          allow(Ahoy).to receive(:track_bots).and_return(true)

          post select_organization_form_submission_path(submission, organization_id: organization.id)
          get changes_form_submission_path(submission)

          page = Nokogiri::HTML(response.body).text.squish
          expect(page).to include("From linking", "new.example.org (replaced “old.example.org”)",
                                  "Primary (9 Elm St, Dallas, TX 75201) No (replaced “Yes”)",
                                  "Facilitator at Harbor Family Shelter", "9 Elm St, Dallas, TX 75201")
          expect(page).not_to include("(replaced “#{dallas.id}”)")
        end

        it "asks for confirmation before linking, naming what it will change" do
          add_answer("organization_name", "Harbor Family Shelter")

          get link_organization_form_submission_path(submission)

          expect(response.body).to include("data-turbo-confirm=\"Linking applies the person&#39;s form answers to this organization:")
        end

        it "writes the submission's org answers and warns about the values it replaced" do
          add_answer("organization_name", "Harbor Family Shelter")
          add_answer("organization_website", "https://harbor.example.org")
          organization = create(:organization, name: "Harbor Family Shelter", organization_type: "School")
          field = form.form_fields.find_by(field_identifier: "organization_type") ||
                  create(:form_field, form: form, field_identifier: "organization_type")
          create(:form_answer, form_submission: submission, form_field: field, submitted_answer: "Government Agency")

          post select_organization_form_submission_path(submission, organization_id: organization.id)

          expect(organization.reload.website_url).to eq("https://harbor.example.org")
          expect(organization.organization_type).to eq("Government Agency")
          expect(flash[:warning]).to include("replaced saved values", "was “School”", "reapply")
        end
      end

      context "for an event registration submission" do
        let(:form) { create(:form, role: "registration", name: "Facilitator Training Registration") }
        let(:training) { create(:event, :published, facilitator_training: true, start_date: Time.find_zone(Event::PROGRAM_ZONE).local(2026, 9, 12, 10)) }
        let(:submission) { create(:form_submission, form: form, person: person, role: "registration", event: training) }
        let!(:registration) { create(:event_registration, event: training, registrant: person, created_at: Time.zone.local(2026, 8, 3, 18)) }

        before do
          add_answer("organization_name", "Acme Inc")
          add_answer("organization_position", "SELS")
        end

        it "adds only the job affiliation, undated, while the registrant isn't marked attended" do
          organization = create(:organization, name: "Acme Inc")

          post select_organization_form_submission_path(submission, organization_id: organization.id)

          expect(person.affiliations.where(organization: organization).pluck(:title, :start_date))
            .to contain_exactly([ "SELS", nil ])
        end

        it "adds the Facilitator affiliation for an attended registrant, dated to the training" do
          registration.update!(status: "attended")
          organization = create(:organization, name: "Acme Inc")

          post select_organization_form_submission_path(submission, organization_id: organization.id)

          expect(person.affiliations.where(organization: organization).map { |a| [ a.display_title, a.start_date ] })
            .to contain_exactly([ "SELS", nil ], [ "Facilitator", Date.new(2026, 9, 12) ])
        end

        it "links the org to the registration, pinned to the submission" do
          organization = create(:organization, name: "Acme Inc")

          post select_organization_form_submission_path(submission, organization_id: organization.id)

          link = registration.event_registration_organizations.sole
          expect(link.organization).to eq(organization)
          expect(link.form_submission).to eq(submission)
        end

        it "adds only the job affiliation for an event that isn't a facilitator training" do
          training.update!(facilitator_training: false)
          organization = create(:organization, name: "Acme Inc")

          post select_organization_form_submission_path(submission, organization_id: organization.id)

          expect(person.affiliations.where(organization: organization).map(&:display_title)).to eq([ "SELS" ])
        end

        it "names the registration and both affiliations on the editor" do
          get link_organization_form_submission_path(submission)

          expect(response.body).to include("Links it to their #{training.title} registration")
          expect(response.body).to include("and as a Facilitator")
        end

        it "shows no agreement processing panel" do
          get form_submission_path(submission)

          expect(response.body).not_to include("Processing")
        end
      end

      context "for an on-demand agreement registered to the on-demand training" do
        let(:form) { create(:form, role: "registration", name: "Collaboration agreement (on-demand)") }
        let(:training) { create(:event, :published, facilitator_training: true, on_demand: true) }
        let(:submission) { create(:form_submission, form: form, person: person, role: "public", event: training) }
        let!(:registration) { create(:event_registration, event: training, registrant: person, status: "attended") }

        it "links the org to the registration, pinned to the submission, when the name doesn't match" do
          add_answer("organization_name", "Acme Inc")
          organization = create(:organization, name: "Acme Corporation")

          post select_organization_form_submission_path(submission, organization_id: organization.id)

          link = registration.event_registration_organizations.sole
          expect(link.organization).to eq(organization)
          expect(link.form_submission).to eq(submission)
        end

        it "ties the job and facilitator affiliations to the registration" do
          add_answer("organization_name", "Acme Inc")
          add_answer("organization_position", "Counselor")
          organization = create(:organization, name: "Acme Corporation")

          post select_organization_form_submission_path(submission, organization_id: organization.id)

          expect(person.affiliations.where(organization: organization).map { |a| [ a.display_title, a.event_registration_id ] })
            .to contain_exactly([ "Counselor", registration.id ], [ "Facilitator", registration.id ])
        end

        it "warns on the editor that linking also changes the registration and affiliations" do
          add_answer("organization_position", "Counselor")

          get link_organization_form_submission_path(submission)

          expect(response.body).to include("Linking an organization here:")
          expect(response.body).to include("Links it to their #{training.title} registration")
          expect(response.body).to include(CGI.escapeHTML("Records it in #{person.first_name}'s affiliations as “Counselor” and as a Facilitator"))
        end

        it "links a second org without tying it to the submission another org already holds" do
          add_answer("organization_name", "Acme Inc")
          add_answer("organization_website", "https://typed.example")
          first = create(:organization, name: "Acme Inc")
          registration.link_submitted_organization!(first, submission: submission)
          second = create(:organization, name: "Zebra Center", website_url: nil)

          post select_organization_form_submission_path(submission, organization_id: second.id)

          links = registration.event_registration_organizations.index_by(&:organization)
          expect(links[first].form_submission).to eq(submission)
          expect(links[second].form_submission).to be_nil
          expect(links[second].form_autofill_changes).to be_empty
        end

        it "links a newly created org to the registration" do
          create(:organization_status, name: "Active")
          add_answer("organization_name", "Lakeside Community College")

          post create_organization_form_submission_path(submission)

          expect(registration.organizations.pluck(:name)).to eq([ "Lakeside Community College" ])
        end
      end

      describe "POST /form_submissions/:id/create_organization" do
        it "creates the organization from the submitted name and links it" do
          create(:organization_status, name: "Active")
          add_answer("organization_name", "Lakeside Community College")
          add_answer("organization_position", "Counselor")

          expect {
            post create_organization_form_submission_path(submission)
          }.to change(Organization, :count).by(1)

          organization = Organization.find_by(name: "Lakeside Community College")
          expect(person.affiliations.where(organization: organization).map(&:display_title)).to contain_exactly("Counselor", "Facilitator")
        end

        it "reuses an existing organization with the submitted name instead of duplicating it" do
          add_answer("organization_name", "harbor family shelter")
          existing = create(:organization, name: "Harbor Family Shelter")

          expect {
            post create_organization_form_submission_path(submission)
          }.not_to change(Organization, :count)

          expect(person.affiliations.where(organization: existing)).to exist
        end

        it "refuses when no organization name was submitted" do
          expect {
            post create_organization_form_submission_path(submission)
          }.not_to change(Organization, :count)

          expect(flash[:alert]).to include("No submitted organization name")
        end
      end

      context "as a non-admin" do
        before { sign_in create(:user) }

        it "denies the editor and the link actions" do
          organization = create(:organization)

          get link_organization_form_submission_path(submission)
          expect(response).to redirect_to(root_path)

          post select_organization_form_submission_path(submission, organization_id: organization.id)
          expect(person.affiliations).to be_empty
        end
      end
    end

    context "when arriving from the bulk payments index" do
      before { sign_in admin }

      let(:event) { create(:event) }

      before do
        EventForm.create!(event: event, form: submission.form, role: "bulk_payment")
        submission.update!(role: "bulk_payment")
      end

      it "points the back link at bulk payments" do
        get form_submission_path(submission, return_to: "bulk_payments")

        expect(response.body).to include(bulk_payments_event_path(event))
        expect(response.body).to include("Back to bulk payments")
      end

      it "points the back link at the event without the return_to context" do
        get form_submission_path(submission)

        expect(response.body).to include("Back to event")
        expect(response.body).not_to include("Back to bulk payments")
      end
    end

    context "as a non-admin" do
      before { sign_in create(:user) }

      it "redirects away" do
        get form_submission_path(submission)

        expect(response).to redirect_to(root_path)
      end
    end
  end

  describe "GET /form_submissions/:id/changes" do
    def stamp(name, resource_type:, resource_id: 0, properties: {})
      create(:ahoy_event, name: name, properties: {
        "resource_type" => resource_type, "resource_id" => resource_id,
        "form_submission_id" => submission.id
      }.merge(properties))
    end

    context "as an admin" do
      before { sign_in admin }

      it "renders what the submission changed, grouped by record" do
        org = create(:organization, name: "Riverside Community Arts")
        stamp("update.organization", resource_type: "Organization", resource_id: org.id,
              properties: { "resource_title" => org.name,
                            "changes" => { "website_url" => { "before" => "old.com", "after" => "new.com" } } })

        get changes_form_submission_path(submission)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("What this form submission changed")
        expect(response.body).to include("Riverside Community Arts")
        expect(response.body).to include("Replaced")
        expect(response.body).to include("new.com")
      end

      it "renders an update to an existing phone, grouped under its owner" do
        person = create(:person, first_name: "Robin", last_name: "Sample")
        phone = create(:contact_method, contactable: person)
        stamp("update.contact_method", resource_type: "ContactMethod", resource_id: phone.id,
              properties: { "changes" => { "value" => { "before" => "555-0100", "after" => "555-0199" } } })

        get changes_form_submission_path(submission)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Robin Sample")
        expect(response.body).to include("555-0199")
      end

      it "shows an empty state when no existing record was changed" do
        get changes_form_submission_path(submission)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("didn't change any existing records")
      end

      it "returns to the event registrant submissions when arriving from there" do
        submission = create(:form_submission, :with_event)

        get changes_form_submission_path(submission, return_to: "event_registrant_submissions")

        expect(response.body).to include("Back to submissions")
        expect(response.body).to include(event_registrant_submissions_path(submission.resolved_event, person_id: submission.person_id, anchor: "form-submission-#{submission.id}"))
      end
    end

    context "as a non-admin" do
      before { sign_in create(:user) }

      it "redirects away" do
        get changes_form_submission_path(submission)

        expect(response).to redirect_to(root_path)
      end
    end
  end
end
