require "rails_helper"
require "csv"

RSpec.describe "EventRegistrations", type: :request do
  include ActionView::RecordIdentifier

  let(:regular_user) { create(:user, :with_person, email: "john.doe@example.com") }
  let(:admin)        { create(:user, :with_person, super_user: true) }
  let(:other_user)   { create(:user, :with_person) }

  let(:event)        { create(:event, title: "Test Event") }
  let(:new_event)    { create(:event) }

  let!(:existing_registration) { create(:event_registration, event: event, registrant: regular_user.person) }

  # ============================================================
  # ADMIN
  # ============================================================
  context "as an admin" do
    before { sign_in admin }

    describe "GET /event_registrations" do
      it "can access index" do
        get event_registrations_path
        expect(response).to have_http_status(:success)
      end

      it "opens the registrant's snapshot from the registrant card" do
        get event_registrations_path

        link = Nokogiri::HTML(response.body).at_css("a[href='#{person_snapshot_path(regular_user.person)}']")
        expect(link).to be_present
        expect(link["data-turbo-stream"]).to eq("true")
      end

      it "links a registrant's submissions from one icon, counting each time they submitted" do
        form = create(:form)
        scholarship_form = create(:form)
        create(:event_form, :registration, event: event, form: form)
        create(:event_form, :scholarship, event: event, form: scholarship_form)
        first_sitting = Time.zone.local(2026, 9, 1, 10)
        create(:form_submission, person: regular_user.person, form: form, event: event, role: "registration", created_at: first_sitting)
        create(:form_submission, person: regular_user.person, form: scholarship_form, event: event, role: "scholarship", created_at: first_sitting + 1.second)
        create(:form_submission, person: regular_user.person, form: form, event: event, role: "registration", created_at: first_sitting + 3.days)

        get event_registrations_path

        link = Nokogiri::HTML(response.body).at_css("a[href='#{event_registrant_submissions_path(event, person_id: regular_user.person.id, return_to: "index")}']")
        expect(link).to be_present
        expect(link["title"].lines.size).to eq(2)
        expect(link["title"].lines.first).to include(" + ")
        expect(link.text.strip).to eq("2")
      end

      it "links to the selected event's dashboard when one is filtered" do
        event.update!(abbreviation: "TAC261")
        get event_registrations_path(event_id: event.id)
        expect(response.body).to include("TAC261 event dashboard")
        expect(response.body).to include(dashboard_event_path(event))
      end

      describe "sorting" do
        let(:row_ids) { Nokogiri::HTML(response.body).css("tbody tr[id^='event_registration_']").map { |tr| tr["id"] } }
        let!(:zed) do
          create(:event_registration, event: create(:event, title: "Alpha Event"),
                                      registrant: create(:person, first_name: "Zed", last_name: "Sortable"),
                                      created_at: 3.days.ago)
        end
        let!(:amy) do
          create(:event_registration, event: create(:event, title: "Zulu Event"),
                                      registrant: create(:person, first_name: "Amy", last_name: "Sortable"),
                                      created_at: 1.day.ago)
        end

        it "sorts by registrant name" do
          get event_registrations_path(sort: "registrant", direction: "asc")
          expect(row_ids.index(dom_id(amy))).to be < row_ids.index(dom_id(zed))
        end

        it "sorts by event title" do
          get event_registrations_path(sort: "event", direction: "asc")
          expect(row_ids.index(dom_id(zed))).to be < row_ids.index(dom_id(amy))
        end

        it "sorts by date registered, newest first, by default" do
          get event_registrations_path
          expect(row_ids.index(dom_id(amy))).to be < row_ids.index(dom_id(zed))
        end

        it "sorts by date registered, oldest first" do
          get event_registrations_path(sort: "created_at", direction: "asc")
          expect(row_ids.index(dom_id(zed))).to be < row_ids.index(dom_id(amy))
        end

        it "keeps the active filters on the header links" do
          get event_registrations_path(event_type: "live")
          link = Nokogiri::HTML(response.body).css("thead a").find { |a| a.text.include?("Registrant") }
          expect(link["href"]).to include("event_type=live", "sort=registrant")
        end
      end

      it "shows no event-dashboard link with no event filtered" do
        get event_registrations_path
        expect(response.body).not_to include("event dashboard")
      end

      it "filters registrations by organization_id" do
        organization = create(:organization)
        matching_reg = create(:event_registration)
        create(:event_registration_organization, event_registration: matching_reg, organization: organization)

        get event_registrations_path(organization_id: organization.id)
        expect(response).to have_http_status(:success)
        expect(response.body).to include(matching_reg.registrant.name)
        expect(response.body).not_to include(existing_registration.registrant.name)
      end

      it "filters to registrations linked to no organization" do
        linked = create(:event_registration)
        create(:event_registration_organization, event_registration: linked)

        get event_registrations_path(organization_id: EventRegistration::NO_ORGANIZATION)
        expect(response.body).to include(existing_registration.registrant.name)
        expect(response.body).not_to include(linked.registrant.name)
      end

      it "filters by event search (abbreviation or title), showing the box only then" do
        tac = create(:event, title: "Spring cohort", abbreviation: "TAC261")
        matching = create(:event_registration, event: tac)

        get event_registrations_path
        expect(response.body).not_to include("Event search")

        get event_registrations_path(event_search: "TAC")
        expect(response.body).to include("Event search")
        expect(response.body).to include(matching.registrant.name)
        expect(response.body).not_to include(existing_registration.registrant.name)
      end

      it "shows a mixed event-type drill-in as its own selected option" do
        get event_registrations_path(event_type: "live,other")
        option = Nokogiri::HTML(response.body).at_css("select#event_type option[selected]")
        expect(option.text).to eq("Live trainings + Other events")
      end

      it "filters registrations by ce_status" do
        needs_license = create(:event_registration)
        placeholder = create(:professional_license, :placeholder, person: needs_license.registrant)
        create(:continuing_education_registration, event_registration: needs_license, professional_license: placeholder)

        get event_registrations_path(ce_status: "needs_license")
        expect(response).to have_http_status(:success)
        expect(response.body).to include(needs_license.registrant.name)
        expect(response.body).not_to include(existing_registration.registrant.name)
      end

      it "filters registrations by attendance status" do
        no_show = create(:event_registration, status: "no_show")

        get event_registrations_path(attendance_status: "no_show")
        expect(response).to have_http_status(:success)
        expect(response.body).to include(no_show.registrant.name)
        expect(response.body).not_to include(existing_registration.registrant.name)
      end

      it "filters registered to include people who transferred out while still registered" do
        moved = create(:event_registration).tap { |reg| reg.update!(status: "transferred_out") }
        moved_no_show = create(:event_registration, status: "no_show").tap { |reg| reg.update!(status: "transferred_out") }

        get event_registrations_path(attendance_status: "registered")
        expect(response).to have_http_status(:success)
        expect(response.body).to include(moved.registrant.name)
        expect(response.body).to include(existing_registration.registrant.name)
        expect(response.body).not_to include(moved_no_show.registrant.name)
      end

      it "filters registrations by event year" do
        this_year = create(:event_registration, event: create(:event, start_date: Date.new(2026, 5, 1)))
        last_year = create(:event_registration, event: create(:event, start_date: Date.new(2025, 5, 1)))

        get event_registrations_path(event_year: 2026)
        expect(response).to have_http_status(:success)
        expect(response.body).to include(this_year.registrant.name)
        expect(response.body).not_to include(last_year.registrant.name)
      end

      it "filters registrations by event type" do
        training_reg = create(:event_registration, event: create(:event, facilitator_training: true))

        get event_registrations_path(event_type: "trainings")
        expect(response).to have_http_status(:success)
        expect(response.body).to include(training_reg.registrant.name)
        expect(response.body).not_to include(existing_registration.registrant.name)
      end

      it "filters registrations by payment status" do
        paid_event = create(:event, cost_cents: 1000)
        paid = create(:event_registration, event: paid_event)
        create(:allocation, source: create(:payment, amount_cents: 1000, amount_cents_remaining: 1000),
                            allocatable: paid, amount: 1000)
        unpaid = create(:event_registration, event: paid_event)

        get event_registrations_path(payment_status: "paid")
        expect(response).to have_http_status(:success)
        expect(response.body).to include(paid.registrant.name)
        expect(response.body).not_to include(unpaid.registrant.name)
      end

      it "filters registrations by funder (org-subsidized vs grant-funded)" do
        org_subsidized = create(:event_registration)
        unfunded = create(:scholarship, recipient: org_subsidized.registrant, amount_cents: 1000)
        create(:allocation, source: unfunded, allocatable: org_subsidized, amount: 1000)
        grant_funded = create(:event_registration)
        funded = create(:scholarship, recipient: grant_funded.registrant, grant: create(:grant), amount_cents: 1000)
        create(:allocation, source: funded, allocatable: grant_funded, amount: 1000)

        get event_registrations_path(funder: "awbw")
        expect(response.body).to include(org_subsidized.registrant.name)
        expect(response.body).not_to include(grant_funded.registrant.name)

        get event_registrations_path(funder: "external")
        expect(response.body).to include(grant_funded.registrant.name)
        expect(response.body).not_to include(org_subsidized.registrant.name)
      end

      it "exports CSV with headers and data only (no captions)" do
        get event_registrations_path, params: { format: :csv }

        expect(response).to have_http_status(:success)
        expect(response.media_type).to eq("text/csv")
        expect(response.headers["Content-Disposition"]).to include("attachment")
        expect(response.headers["Content-Disposition"]).to include(".csv")

        rows = CSV.parse(response.body)
        expect(rows.size).to be >= 1
        expect(rows.first).to eq([ "First name", "Last name", "Email", "Phone", "Event", "Status", "Scholarship", "Scholarship completed", "Payment status", "Intends to pay", "Payment total", "Paid amount", "Scholarship amount", "Discounted amount", "Other transfer registration total", "Other transfer registration paid", "Other transfer registration scholarship", "Other transfer registration discounted", "CE status", "CE paid", "Other transfer registration CE paid", "CE due" ])

        data_rows = rows.drop(1)
        expect(data_rows).not_to be_empty
        person = regular_user.person
        expected_row = [
          person.first_name.to_s,
          person.last_name.to_s,
          person.preferred_email.to_s,
          person.phone_number.to_s,
          event.title.to_s,
          "Registered",
          "No",
          "No",
          "Due",
          "No",
          *Array.new(12, "")
        ]
        expect(data_rows).to include(expected_row)
      end

      it "exports every filtered registration, not just the page on screen, in the page's sort order" do
        firsts = %w[Csvalpha Csvbravo Csvcharlie].map do |first_name|
          create(:event_registration, event: event, registrant: create(:person, first_name: first_name)).registrant.first_name
        end

        get event_registrations_path, params: { format: :csv, event_id: event.id, number_of_items_per_page: 1, sort: "created_at", direction: "asc" }

        exported = CSV.parse(response.body, headers: true).map { |row| row["First name"] }
        expect(exported & firsts).to eq(firsts)
      end

      # The CE, scholarship, payment and phone cells each used to query per row;
      # they're preloaded for the CSV only, so the export stays flat.
      it "exports without querying per registration" do
        add_registration = lambda do
          registration = create(:event_registration, event: event, registrant: create(:person))
          ce = create(:continuing_education_registration, event_registration: registration, cost_cents: 5_000)
          create(:allocation, source: create(:payment, amount_cents: 2_000, amount_cents_remaining: 2_000),
                              allocatable: ce, amount: 2_000)
          ContactMethod.create!(contactable: registration.registrant, kind: "phone", value: "555-0100")
        end
        query_count = lambda do
          count = 0
          counter = ->(_name, _start, _finish, _id, payload) { count += 1 unless payload[:name].to_s.match?(/SCHEMA|TRANSACTION/) }
          ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { get event_registrations_path(format: :csv) }
          count
        end

        add_registration.call
        get event_registrations_path(format: :csv) # warm up: the first request of a session also loads the signed-in user
        baseline = query_count.call
        3.times { add_registration.call }

        expect(query_count.call).to eq(baseline)
      end

      it "annotates the CSV Status column for a transferred-in registration" do
        source = create(:event_registration, status: "transferred_out")
        create(:event_registration, event: new_event, registrant: source.registrant, status: "attended", transferred_from_registration: source)

        get event_registrations_path, params: { format: :csv }

        status_cells = CSV.parse(response.body).drop(1).map { |row| row[5] }
        expect(status_cells).to include("Attended (transferred in)")
      end

      it "shows a transfer's money once, on the registration it sits on, with the award on the transferred-in row" do
        old_event = create(:event, title: "Spring training", cost_cents: 10_000)
        new_event.update!(title: "Fall training")
        registrant = create(:person, first_name: "Movedover")
        source = create(:event_registration, event: old_event, registrant: registrant, status: "transferred_out")
        incoming = create(:event_registration, event: new_event, registrant: registrant, transferred_from_registration: source)
        create(:allocation, source: create(:payment, amount_cents: 6_000, amount_cents_remaining: nil), allocatable: source, amount: 6_000)
        create(:allocation, source: create(:scholarship, recipient: registrant, amount_cents: 3_000), allocatable: source, amount: 3_000)
        create(:allocation, source: create(:payment, amount_cents: 1_000, amount_cents_remaining: nil), allocatable: incoming, amount: 1_000)

        get event_registrations_path, params: { format: :csv, registrant_id: registrant.id }

        rows = CSV.parse(response.body, headers: true).index_by { |row| row["Event"] }
        money = lambda do |row|
          row.to_h.values_at("Scholarship", "Payment status", "Payment total", "Paid amount", "Scholarship amount",
            "Other transfer registration total", "Other transfer registration paid", "Other transfer registration scholarship")
        end
        expect(money.call(rows[old_event.title])).to eq([ "Yes", "Paid", "$90", "$60", "$30", "$10", "$10", "" ])
        expect(money.call(rows[new_event.title])).to eq([ "Yes", "Paid", "$10", "$10", "", "$90", "$60", "$30" ])
      end

      context "registration form icon" do
        let(:reg_form) { create(:form, :standalone, name: "Registration Form") }
        let(:person) { existing_registration.registrant }

        it "shows the registrants page's blue icon when person submitted the current registration form" do
          create(:event_form, event: event, form: reg_form, role: "registration")
          create(:form_submission, person: person, form: reg_form, event: event)

          get event_registrations_path

          expect(response.body).to include("fa-regular fa-file-lines")
          expect(response.body).to include("text-blue-600")
        end

        it "shows gray icon when person has not submitted any form" do
          create(:event_form, event: event, form: reg_form, role: "registration")

          get event_registrations_path

          expect(response.body).to include("fa-regular fa-file-lines")
        end

        it "shows the gray icon for a payer whose only submission is a bulk payment" do
          create(:event_form, event: event, form: reg_form, role: "registration")
          bulk_form = create(:form)
          create(:event_form, event: event, form: bulk_form, role: "bulk_payment")
          create(:form_submission, person: person, form: bulk_form, event: event, role: "bulk_payment")

          get event_registrations_path

          expect(response.body).to include("No registration form submitted")
          expect(response.body).not_to include(event_registrant_submissions_path(event, person_id: person.id, return_to: "index"))
        end

        it "does not show any form icon when event has no forms" do
          get event_registrations_path

          expect(response.body).not_to include("fa-file-lines")
        end
      end

      context "over-allocation icon" do
        it "flags an over-allocated registration with a warning icon and the amount" do
          existing_registration.event.update!(cost_cents: 1_000)
          create(:allocation, allocatable: existing_registration, amount: 1_000,
            source: create(:payment, amount_cents: 1_000, amount_cents_remaining: 1_000))
          existing_registration.event.update_columns(cost_cents: 600)

          get event_registrations_path

          expect(response.body).to include("fa-solid fa-triangle-exclamation")
          expect(response.body).to include("$4 over-allocated")
        end

        it "does not flag a normally-allocated registration" do
          existing_registration.event.update!(cost_cents: 1_000)
          create(:allocation, allocatable: existing_registration, amount: 1_000,
            source: create(:payment, amount_cents: 1_000, amount_cents_remaining: 1_000))

          get event_registrations_path

          expect(response.body).not_to include("fa-solid fa-triangle-exclamation")
        end
      end

      it "paginates results" do
        additional = create_list(:event_registration, 3)

        get event_registrations_path, params: { number_of_items_per_page: 1 }

        expect(response).to have_http_status(:success)

        # Newest registration first by default.
        first_dom_id = ActionView::RecordIdentifier.dom_id(additional.last)
        other_dom_id = ActionView::RecordIdentifier.dom_id(existing_registration)

        expect(response.body).to include(first_dom_id)
        expect(response.body).not_to include(other_dom_id)
      end
    end

    describe "PATCH /event_registrations/:id/update_onboarding" do
      # Two-day event (day_count == 2) so a single day is a partial attendance.
      let(:two_day_event) { create(:event, start_date: 12.days.from_now, end_date: 13.days.from_now) }
      let(:registration) { create(:event_registration, event: two_day_event, status: "registered") }

      def toggle_day(field, value)
        patch update_onboarding_event_registration_path(registration),
              params: { field: field, value: value },
              headers: { "Accept" => "text/vnd.turbo-stream.html" }
      end

      it "flips registered → incomplete_attendance when one day is checked" do
        toggle_day("completed_day_1", "1")
        expect(registration.reload.status).to eq("incomplete_attendance")
      end

      it "flips to attended once both days are checked" do
        registration.update!(completed_day_1: true, status: "incomplete_attendance")
        toggle_day("completed_day_2", "1")
        expect(registration.reload.status).to eq("attended")
      end

      it "rolls back to registered when the last checked day is unchecked" do
        registration.update!(completed_day_1: true, status: "incomplete_attendance")
        toggle_day("completed_day_1", "0")
        expect(registration.reload.status).to eq("registered")
      end

      it "re-renders the attendance badge in the turbo stream when the status changes" do
        toggle_day("completed_day_1", "1")
        expect(response.body).to include("attendance_status_event_registration_#{registration.id}")
      end

      it "does not touch a cancelled registration" do
        registration.update!(status: "cancelled")
        toggle_day("completed_day_1", "1")
        expect(registration.reload.status).to eq("cancelled")
      end
    end

    describe "PATCH /event_registrations/:id/toggle_certificate_issued" do
      let(:registration) { create(:event_registration, event: event) }

      def toggle_certificate(value)
        patch toggle_certificate_issued_event_registration_path(registration),
              params: { value: value },
              headers: { "Accept" => "text/vnd.turbo-stream.html" }
      end

      it "marks the registration's certificate issued" do
        toggle_certificate("1")
        expect(registration.reload).to be_certificate_sent
      end

      it "clears the certificate when unchecked" do
        registration.mark_certificate_sent!
        toggle_certificate("0")
        expect(registration.reload).not_to be_certificate_sent
      end

      it "shows Available instead of the slider once the certificate unlocks on its own" do
        event.update!(start_date: 3.days.ago, end_date: 2.days.ago)
        registration.update!(status: "attended")

        toggle_certificate("0")

        expect(response.body).to include("Available")
        expect(response.body).to include("Unlocked: #{EventRegistration::CERTIFICATE_REQUIREMENTS}")
        expect(response.body).not_to include('type="checkbox"')
      end

      it "spells out the unlock requirements on the slider" do
        toggle_certificate("0")

        expect(response.body).to include("Unlocks automatically once #{EventRegistration::CERTIFICATE_REQUIREMENTS}")
      end

      it "keeps the slider (switched on) once marked available, so it can be switched off" do
        toggle_certificate("1")

        expect(response.body).to match(/type="checkbox"[^>]*checked="checked"/)
        expect(response.body).not_to include("Available")
      end

      it "leaves a CE registrant's CE certificate alone" do
        ce = create(:continuing_education_registration, event_registration: registration)

        toggle_certificate("1")

        expect(registration.reload).to be_certificate_sent
        expect(ce.reload.certificate_sent_at).to be_nil
      end
    end

    describe "PATCH /event_registrations/:id/toggle_ce_certificate_issued" do
      let(:registration) { create(:event_registration, event: event) }
      let!(:ce) { create(:continuing_education_registration, event_registration: registration) }

      def toggle_ce_certificate(value)
        patch toggle_ce_certificate_issued_event_registration_path(registration),
              params: { value: value },
              headers: { "Accept" => "text/vnd.turbo-stream.html" }
      end

      it "drives the CE certificate, so it stays in sync with the CE edit page" do
        toggle_ce_certificate("1")
        expect(ce.reload.certificate_sent_at).to be_present
        expect(registration.reload).not_to be_certificate_sent

        toggle_ce_certificate("0")
        expect(ce.reload.certificate_sent_at).to be_nil
      end

      it "refreshes the row's CE badge alongside the slider" do
        toggle_ce_certificate("1")

        stream = Capybara.string(response.body)
        expect(stream).to have_css("turbo-stream[action='replace'][target='#{ActionView::RecordIdentifier.dom_id(registration, :ce_certificate_issued)}']")
        expect(stream).to have_css("turbo-stream[action='replace'][target='#{ActionView::RecordIdentifier.dom_id(registration, :ce_status)}']")
        expect(response.body).to include("Issued")
      end

      it "refreshes the event certificate cell, which an issued CE certificate makes available" do
        toggle_ce_certificate("1")

        stream = Capybara.string(response.body)
        expect(stream).to have_css("turbo-stream[action='replace'][target='#{ActionView::RecordIdentifier.dom_id(registration, :certificate_issued)}']")
        expect(response.body).to include("Available")
      end
    end

    describe "POST /event_registrations" do
      it "creates registration and redirects admin to confirm page" do
        expect {
          post event_registrations_path,
               params: { return_to: "registrants", event_registration: { event_id: event.id, registrant_id: admin.person.id } }
        }.to change(EventRegistration, :count).by(1)

        registration = EventRegistration.last
        expect(response).to redirect_to(confirm_event_registration_path(registration, return_to: "registrants"))
      end

      it "gives the registrant a user account with basic access" do
        person = create(:person, :without_user, email: "admin-created@example.com")

        post event_registrations_path,
             params: { event_registration: { event_id: event.id, registrant_id: person.id } }

        expect(person.reload.user).to be_present
        expect(person.user.basic_access?).to be(true)
      end

      it "registers a person whose portal access was revoked without granting access" do
        person = create(:person, :without_access)
        AccountRoles.grant!(person.user, :basic)
        AccountRoles.end!(person.user, :basic, reason: "revoked")

        expect {
          post event_registrations_path,
               params: { return_to: "registrants", event_registration: { event_id: event.id, registrant_id: person.id } }
        }.to change(EventRegistration, :count).by(1)

        expect(response).to redirect_to(confirm_event_registration_path(EventRegistration.last, return_to: "registrants"))
        expect(person.reload.user.basic_access?).to be(false)
      end

      it "handles a concurrent duplicate insert without raising" do
        # Simulate the race where two requests both pass the uniqueness
        # validation before either inserts, so the DB unique index rejects the
        # second insert. The controller must rescue this and not 500.
        allow_any_instance_of(EventRegistration).to receive(:save).and_raise(
          ActiveRecord::RecordNotUnique.new("Duplicate entry")
        )

        expect {
          post event_registrations_path,
               params: { return_to: "registrants", event_registration: { event_id: event.id, registrant_id: regular_user.person.id } }
        }.not_to change(EventRegistration, :count)

        expect(response).to redirect_to(registrants_event_path(event))
        expect(flash[:alert]).to be_present
      end
    end

    describe "GET /event_registrations/:id/confirm" do
      it "renders the confirm page" do
        get confirm_event_registration_path(existing_registration, return_to: "registrants")
        expect(response).to have_http_status(:success)
      end

      it "warns when the registrant's portal access is revoked" do
        user = existing_registration.registrant.user
        AccountRoles.grant!(user, :basic)
        AccountRoles.end!(user, :basic, reason: "revoked")

        get confirm_event_registration_path(existing_registration, return_to: "registrants")

        expect(response.body).to include("Portal access is revoked")
      end
    end

    describe "POST /event_registrations/:id/process_confirm" do
      it "redirects to registrants page when return_to is registrants" do
        post process_confirm_event_registration_path(existing_registration),
             params: { return_to: "registrants" }

        expect(response).to redirect_to(registrants_event_path(existing_registration.event))
        expect(flash[:notice]).to eq("Registration created.")
      end

      it "redirects to ticket page when return_to is ticket" do
        post process_confirm_event_registration_path(existing_registration),
             params: { return_to: "ticket" }

        expect(response).to redirect_to(registration_ticket_path(existing_registration.slug))
      end

      it "sends only confirmation email when selected alone" do
        allow(NotificationServices::CreateNotification).to receive(:call)

        post process_confirm_event_registration_path(existing_registration),
             params: { return_to: "registrants", send_confirmation_email: "1" }

        expect(flash[:notice]).to include("Registration confirmation email sent")
        expect(flash[:notice]).not_to include("Admin notification")
      end

      it "sends only admin FYI when selected alone" do
        allow(NotificationServices::CreateNotification).to receive(:call)

        post process_confirm_event_registration_path(existing_registration),
             params: { return_to: "registrants", send_admin_fyi: "1" }

        expect(flash[:notice]).to include("Admin notification email sent")
        expect(flash[:notice]).not_to include("Registration confirmation")
      end

      it "sends both emails when both selected" do
        allow(NotificationServices::CreateNotification).to receive(:call)

        post process_confirm_event_registration_path(existing_registration),
             params: { return_to: "registrants", send_confirmation_email: "1", send_admin_fyi: "1" }

        expect(flash[:notice]).to include("Registration confirmation email sent")
        expect(flash[:notice]).to include("Admin notification email sent")
      end

      it "skips with no actions when nothing selected" do
        post process_confirm_event_registration_path(existing_registration),
             params: { return_to: "registrants" }

        expect(flash[:notice]).to eq("Registration created.")
      end
    end

    describe "account actions from the registrants page" do
      let(:student) { create(:person, :without_user, email: "student@example.com") }
      let!(:registration) { create(:event_registration, event: event, registrant: student) }

      it "creates the user and grants basic without sending an email" do
        expect {
          post event_registration_account_path(registration)
        }.to change { student.reload.user }.from(nil)
          .and change(PasswordlessToken, :count).by(0)

        expect(student.user.basic_access?).to be(true)
        expect(flash[:notice]).to include("Portal access granted")
      end

      it "regrants basic access to a revoked account" do
        person = create(:person, :without_access, email: "revoked@example.com")
        AccountRoles.grant!(person.user, :basic)
        AccountRoles.end!(person.user, :basic, reason: "revoked")
        revoked_registration = create(:event_registration, event: event, registrant: person)

        patch event_registration_account_path(revoked_registration)

        expect(person.reload.user.basic_access?).to be(true)
        expect(flash[:notice]).to include("restored")
      end

      context "on a facilitator training" do
        let(:event) { create(:event, facilitator_training: true) }

        it "sends the welcome and comps the first year of membership" do
          expect {
            post event_registration_welcome_path(registration)
          }.to have_enqueued_mail(WelcomeMailer, :training)
            .and change { student.reload.memberships.count }.by(1)

          expect(flash[:notice]).to include("Welcome email sent")
        end

        it "refuses a revoked account" do
          person = create(:person, :without_access, email: "revoked-student@example.com")
          AccountRoles.grant!(person.user, :basic)
          AccountRoles.end!(person.user, :basic, reason: "revoked")
          revoked_registration = create(:event_registration, event: event, registrant: person)

          expect {
            post event_registration_welcome_path(revoked_registration)
          }.not_to have_enqueued_mail(WelcomeMailer, :training)

          expect(flash[:alert]).to include("revoked")
        end
      end

      it "is admin-only" do
        sign_in regular_user

        post event_registration_account_path(registration)

        expect(response).to redirect_to(root_path)
        expect(student.reload.user).to be_nil
      end
    end

    describe "GET /event_registrations/:id/edit" do
      def changes_link_dates
        Nokogiri::HTML(response.body).css("a[href*='/changes'] span.text-xs.font-normal").map(&:text)
      end

      it "stacks the heading, the registrant's name as a person edit link, then the event" do
        get edit_event_registration_path(existing_registration)

        heading = Nokogiri::HTML(response.body).at_xpath("//h1[contains(., 'Edit registration')]")
        name_line, event_line = heading.xpath("following-sibling::p")
        link = name_line.at_css("a[href='#{edit_person_path(existing_registration.registrant)}']")

        expect(link.text).to eq(existing_registration.registrant.full_name)
        expect(event_line.text).to include(existing_registration.event.title)
      end

      it "keeps the registrant's snapshot trigger turbo-enabled inside the non-Turbo form" do
        get edit_event_registration_path(existing_registration)

        form = Nokogiri::HTML(response.body).at_css(%(form[data-turbo="false"]))
        link = form.at_css("a[href='#{person_snapshot_path(existing_registration.registrant)}']")

        expect(link).to be_present
        expect(link["data-turbo"]).to eq("true")
        expect(link["data-turbo-stream"]).to eq("true")
      end

      it "offers to transfer a partial attendance at another training here so they count once" do
        march = create(:event_registration, registrant: existing_registration.registrant,
          event: create(:event, title: "March Training"), status: "incomplete_attendance")

        get edit_event_registration_path(existing_registration)

        link = Nokogiri::HTML(response.body)
          .at_css("a[href='#{transfer_event_registration_path(march, destination_event_id: existing_registration.event_id)}']")
        expect(link).to be_present
        expect(response.body).to include("Partial at March Training")
      end

      it "suggests a transfer on a partial attendance finishing at a later training" do
        existing_registration.update!(status: "incomplete_attendance")

        get edit_event_registration_path(existing_registration)

        expect(response.body).to include("Finishing at a later training?")
        expect(Nokogiri::HTML(response.body).at_css("a[href='#{transfer_event_registration_path(existing_registration)}']")).to be_present
      end

      it "stops offering another scholarship once the awards cover the cost" do
        existing_registration.event.update!(cost_cents: 10_000)
        scholarship = create(:scholarship, recipient: existing_registration.registrant, amount_cents: 10_000)
        create(:allocation, source: scholarship, allocatable: existing_registration, amount: 10_000)

        get edit_event_registration_path(existing_registration)

        card = Nokogiri::HTML5(response.body).at_css("#scholarship-card")
        expect(card.text).to include("Paid in full — no room for another scholarship")
        expect(card.text).not_to include("Add another scholarship")
      end

      it "stops offering another scholarship once the transfer destination covers the cost" do
        existing_registration.event.update!(cost_cents: 10_000)
        scholarship = create(:scholarship, recipient: existing_registration.registrant, amount_cents: 4_000)
        create(:allocation, source: scholarship, allocatable: existing_registration, amount: 4_000)
        existing_registration.update!(status: "transferred_out")
        destination = create(:event_registration, registrant: existing_registration.registrant,
          transferred_from_registration: existing_registration)
        create(:allocation, allocatable: destination, amount: 6_000,
          source: create(:payment, amount_cents: 6_000, amount_cents_remaining: 6_000))

        get edit_event_registration_path(existing_registration)

        expect(Nokogiri::HTML5(response.body).at_css("#scholarship-card").text).to include("Paid in full — no room for another scholarship")
      end

      it "offers another scholarship while some of the cost is still owed" do
        existing_registration.event.update!(cost_cents: 10_000)
        scholarship = create(:scholarship, recipient: existing_registration.registrant, amount_cents: 4_000)
        create(:allocation, source: scholarship, allocatable: existing_registration, amount: 4_000)

        get edit_event_registration_path(existing_registration)

        expect(Nokogiri::HTML5(response.body).at_css("#scholarship-card").text).to include("Add another scholarship")
      end

      it "explains the amount allocated total in a tooltip" do
        existing_registration.event.update!(cost_cents: 10_000)

        get edit_event_registration_path(existing_registration)

        card = Nokogiri::HTML5(response.body).at_css("#allocations-card")
        expect(card.at_css("[role=tooltip]").text)
          .to eq("Amount allocated is the total for all payments + scholarships + discounts")
      end

      it "renders the expected payment method as an editable select with the registrant's answer selected" do
        existing_registration.update!(expected_payment_method: "Check")

        get edit_event_registration_path(existing_registration)

        expect(response.body).to include("Expected payment method")
        expect(response.body).to include("name=\"event_registration[expected_payment_method]\"")
        expect(response.body).to include("<option selected=\"selected\" value=\"Check\">Check</option>")
      end

      it "flags an over-allocated registration in red on the payments card" do
        existing_registration.event.update!(cost_cents: 1_000)
        create(:allocation, allocatable: existing_registration, amount: 1_000,
          source: create(:payment, amount_cents: 1_000, amount_cents_remaining: 1_000))
        existing_registration.event.update_columns(cost_cents: 600)

        get edit_event_registration_path(existing_registration)

        expect(response.body).to include("Over-allocated")
        expect(response.body).to include("$4 over")
        expect(response.body).to include("text-red-700")
      end

      it "dates the form-changes link even when there was only one submission" do
        reg_form = create(:form, name: "Reg form")
        create(:event_form, :registration, event: event, form: reg_form)
        submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event, role: "registration", created_at: Time.zone.local(2026, 9, 1, 10))
        create(:ahoy_event, name: "update.organization", properties: {
          "resource_type" => "Organization", "resource_id" => create(:organization).id,
          "form_submission_id" => submission.id,
          "changes" => { "website_url" => { "before" => "old.com", "after" => "new.com" } }
        })

        get edit_event_registration_path(existing_registration)

        expect(changes_link_dates).to eq([ "(Sep 1, 2026)" ])
      end

      it "links a transferred-in registration to the answers on the original event, marked in teal" do
        source_event = create(:event, title: "Origin training")
        source = create(:event_registration, event: source_event, registrant: regular_user.person, status: "transferred_out")
        existing_registration.update!(transferred_from_registration: source)
        reg_form = create(:form, name: "Reg form")
        create(:event_form, :registration, event: source_event, form: reg_form)
        submission = create(:form_submission, person: regular_user.person, form: reg_form, event: source_event,
          role: "registration", created_at: Time.zone.local(2026, 9, 1, 10))

        get edit_event_registration_path(existing_registration, return_to: "roster")

        link = Nokogiri::HTML(response.body).at_css("a[href='#{event_registrant_submissions_path(source_event, person_id: regular_user.person.id,
          return_to: "event_registration", event_registration_id: existing_registration.id,
          registration_return_to: "roster", anchor: "form-submission-#{submission.id}")}']")
        expect(link).to be_present
        expect(link.text).to include("Reg form · Sep 1, 2026")
        expect(link["class"]).to include("text-teal-600")
        expect(link["title"]).to start_with("From the original registration for Origin training")
      end

      context "when the registrant submitted the registration form more than once" do
        let(:reg_form) { create(:form, name: "Reg form") }
        let!(:first_submission) { create(:form_submission, person: regular_user.person, form: reg_form, event: event, role: "registration", created_at: Time.zone.local(2026, 9, 1, 10)) }
        let!(:second_submission) { create(:form_submission, person: regular_user.person, form: reg_form, event: event, role: "registration", created_at: Time.zone.local(2026, 10, 2, 10)) }

        before { create(:event_form, :registration, event: event, form: reg_form) }

        def record_change(submission)
          create(:ahoy_event, name: "update.organization", properties: {
            "resource_type" => "Organization", "resource_id" => create(:organization).id,
            "form_submission_id" => submission.id,
            "changes" => { "website_url" => { "before" => "old.com", "after" => "new.com" } }
          })
        end

        it "labels each submission link with its form and date, jumping to that submission" do
          get edit_event_registration_path(existing_registration, return_to: "roster")

          expect(response.body).to include("Reg form · Sep 1, 2026").and include("Reg form · Oct 2, 2026")
          [ first_submission, second_submission ].each do |submission|
            expect(response.body).to include(CGI.escapeHTML(event_registrant_submissions_path(event, person_id: regular_user.person.id,
              return_to: "event_registration", event_registration_id: existing_registration.id,
              registration_return_to: "roster", anchor: "form-submission-#{submission.id}")))
          end
          expect(response.body).not_to include("View form submission #")
        end

        it "links a registration and the scholarship form sent with it as one bundle" do
          scholarship_form = create(:form, name: "Scholarship form")
          create(:event_form, :scholarship, event: event, form: scholarship_form)
          create(:form_submission, person: regular_user.person, form: scholarship_form, event: event, role: "scholarship", created_at: first_submission.created_at + 2.seconds)

          get edit_event_registration_path(existing_registration)

          expect(response.body).to include("Reg form + 1 more · Sep 1, 2026").and include("Reg form · Oct 2, 2026")
          expect(response.body).not_to include("Scholarship form · ")
        end

        it "shows what each registration submission changed" do
          record_change(first_submission)
          record_change(second_submission)

          get edit_event_registration_path(existing_registration)

          expect(response.body).to include(CGI.escapeHTML(changes_form_submission_path(first_submission, return_to: "event_registration", event_registration_id: existing_registration.id)))
          expect(response.body).to include(CGI.escapeHTML(changes_form_submission_path(second_submission, return_to: "event_registration", event_registration_id: existing_registration.id)))
          expect(changes_link_dates).to contain_exactly("(Sep 1, 2026)", "(Oct 2, 2026)")
        end
      end

      it "renders each linked-organization chip as a new-tab link to the org profile" do
        organization = create(:organization, name: "A Window Between Worlds")
        existing_registration.organizations << organization

        get edit_event_registration_path(existing_registration)

        expect(response.body).to include("href=\"#{organization_path(organization)}\"")
        expect(response.body).to include("A Window Between Worlds")
      end

      it "renders a hidden fallback so unchecking the last org still submits an empty set" do
        organization = create(:organization, name: "A Window Between Worlds")
        existing_registration.organizations << organization

        get edit_event_registration_path(existing_registration)

        expect(response.body).to include(
          "<input type=\"hidden\" name=\"event_registration[organization_ids][]\" value=\"\""
        )
      end

      it "shows the record's tracked changes in a change log" do
        create(
          :ahoy_event,
          name: "update.event_registration",
          resource_type: "EventRegistration",
          resource_id: existing_registration.id,
          properties: {
            resource_type: "EventRegistration", resource_id: existing_registration.id,
            changes: { "status" => { "before" => "registered", "after" => "attended" } }
          }
        )

        get edit_event_registration_path(existing_registration)

        expect(response.body).to include("Change log")
        # Rendered by the shared details partial: humanized field, before → after.
        expect(response.body).to include("Status")
        expect(response.body).to include("registered")
        expect(response.body).to include("attended")
      end

      it "shows what a nested record said, not just that one changed" do
        create(
          :ahoy_event,
          name: "update.event_registration",
          resource_type: "EventRegistration",
          resource_id: existing_registration.id,
          properties: {
            resource_type: "EventRegistration", resource_id: existing_registration.id,
            association_changes: {
              comments: [ { action: "added", type: "Comment", id: 1, attributes: { "body" => "Left a voicemail" } } ]
            }
          }
        )

        get edit_event_registration_path(existing_registration)

        expect(response.body).to include("Left a voicemail")
      end

      it "folds a deleted discount and its allocation into the change log" do
        snapshot = { "allocatable_type" => "EventRegistration", "allocatable_id" => existing_registration.id,
                     "source_type" => "Discount", "source_id" => 9_502, "amount" => 50_000 }
        create(:ahoy_event, name: "destroy.allocation", resource_type: "Allocation", resource_id: 9_501,
               properties: { resource_type: "Allocation", resource_id: 9_501, attributes: snapshot })
        create(:ahoy_event, name: "destroy.discount", resource_type: "Discount", resource_id: 9_502,
               properties: { resource_type: "Discount", resource_id: 9_502, attributes: { "id" => 9_502, "amount_cents" => 50_000 } })

        get edit_event_registration_path(existing_registration)

        labels = Nokogiri::HTML(response.body).css("##{ActionView::RecordIdentifier.dom_id(existing_registration, :activity)} span").map { |el| el.text.strip }
        expect(labels).to include("Discount", "Allocation")
      end

      it "says the log is empty rather than disappearing when the record has no tracked activity" do
        get edit_event_registration_path(existing_registration)

        expect(response.body).to include("Change log empty")
      end

      it "shows a Delete button for a deletable registration" do
        get edit_event_registration_path(existing_registration)

        expect(response.body).to include("fa-trash-can")
        expect(response.body).not_to include("reverted payments still count")
      end

      it "points Cancel at the event's registrants roster by default" do
        get edit_event_registration_path(existing_registration)

        cancel_href = Capybara.string(response.body).find_link("Cancel")[:href]
        expect(cancel_href).to start_with(registrants_event_path(existing_registration.event))
      end

      it "points Cancel at the registrations index only when the admin came from it" do
        get edit_event_registration_path(existing_registration, return_to: "index")

        cancel_href = Capybara.string(response.body).find_link("Cancel")[:href]
        expect(cancel_href).to eq(event_registrations_path)
      end


      it "shows the scholarship agreement status on the scholarship card" do
        scholarship = Scholarship.new(recipient: existing_registration.registrant, amount_cents: 1_000)
        scholarship.build_allocation(allocatable: existing_registration, amount: 1_000)
        scholarship.save!

        get edit_event_registration_path(existing_registration)
        expect(response.body).to include("Agreement offered")

        scholarship.update!(agreement_signed: true)
        get edit_event_registration_path(existing_registration)
        expect(response.body).to include("Agreement accepted")
        expect(response.body).not_to include("Agreement offered")
      end

      describe "the scholarship form link" do
        let(:scholarship_form) { create(:form, name: "Scholarship application", role: "scholarship") }

        before { create(:event_form, :scholarship, event:, form: scholarship_form) }

        it "only shows the shareable link while a scholarship is requested and the application is missing" do
          get edit_event_registration_path(existing_registration)
          expect(response.body).not_to include("Scholarship form not completed")

          existing_registration.update!(scholarship_requested: true)
          get edit_event_registration_path(existing_registration)

          expect(response.body).to include("Scholarship form not completed")
          expect(response.body).to include(registration_scholarship_application_path(existing_registration.slug))
        end

        it "hides the link once the application has answers" do
          existing_registration.update!(scholarship_requested: true)
          submission = create(:form_submission, person: existing_registration.registrant,
                                                form: scholarship_form, event:, role: "scholarship")
          create(:form_answer, form_submission: submission,
                               form_field: create(:form_field, form: scholarship_form),
                               submitted_answer: "I need help")

          get edit_event_registration_path(existing_registration)

          expect(response.body).not_to include("Scholarship form not completed")
        end
      end

      it "hides Delete and explains why for a registration with payment records" do
        payment = create(:payment, person: regular_user.person, amount_cents: 1000, amount_cents_remaining: nil)
        create(:allocation, source: payment, allocatable: existing_registration, amount: 1000)

        get edit_event_registration_path(existing_registration)

        expect(response.body).not_to include("fa-trash-can")
        expect(response.body).to include("financial records")
        expect(response.body).to include("reverted payments still count")
      end

      it "prompts to record the destination for a transferred-out registration" do
        existing_registration.update!(status: "transferred_out")

        get edit_event_registration_path(existing_registration)

        expect(response.body).to include("Record where they transferred to")
      end

      it "notes on the source CE card that the hours moved to the destination after a transfer" do
        source_event = create(:event, ce_hours_offered: 6)
        source = create(:event_registration, event: source_event, status: "transferred_out")
        intended = create(:event, title: "Intended Training")
        create(:event_registration, event: intended, registrant: source.registrant, transferred_from_registration: source)
        create(:continuing_education_registration, event_registration: source,
               professional_license: create(:professional_license, person: source.registrant), skip_event_defaults: true)

        get edit_event_registration_path(source)

        expect(response.body).to include("Hours moved to")
        expect(response.body).to include("Intended Training")
      end

      it "shows the transferred-in reg's own CE card noting it transferred from the original" do
        source_event = create(:event, title: "Origin Training", ce_hours_offered: 6)
        source = create(:event_registration, event: source_event, status: "transferred_out")
        incoming = create(:event_registration, event: create(:event, ce_hours_offered: 6),
          registrant: source.registrant, transferred_from_registration: source)
        license = create(:professional_license, person: source.registrant)
        # A real transfer leaves a matching stub on the source; that's what marks
        # the destination record as transfer-carried.
        source.continuing_education_registrations.create!(hours: 0, cost_cents: 4_000,
          skip_event_defaults: true, professional_license: license)
        incoming.continuing_education_registrations.create!(hours: 6, cost_cents: 0,
          skip_event_defaults: true, professional_license: license)

        get edit_event_registration_path(incoming)

        expect(response.body).to include("Transferred from")
        expect(response.body).to include("Origin Training")
      end

      it "offers the normal Add CE control on a transferred-in reg whose source had no CE (#1944)" do
        source = create(:event_registration, event: create(:event, ce_hours_offered: 6), status: "transferred_out")
        incoming = create(:event_registration, event: create(:event, ce_hours_offered: 6),
          registrant: source.registrant, transferred_from_registration: source)

        get edit_event_registration_path(incoming)

        expect(response.body).to include("Add CE registration")
        expect(response.body).not_to include("No CE transferred in")
      end

      it "shows the source event on a transferred-in registration" do
        source = create(:event_registration, event: event, status: "transferred_out")
        incoming = create(:event_registration, event: new_event, transferred_from_registration: source)

        get edit_event_registration_path(incoming)

        expect(response.body).to include("Transferred in from")
        # A "Manage transfer" link points at the source's manage-transfer hub.
        expect(response.body).to include(transfer_event_registration_path(source))
      end

      it "notes which days were completed in the prior training" do
        prior_event = create(:event, start_date: 3.days.ago, end_date: 3.days.ago)
        source = create(:event_registration, event: prior_event, status: "transferred_out", completed_day_1: true)
        incoming = create(:event_registration, event: new_event, registrant: source.registrant,
          transferred_from_registration: source)

        get edit_event_registration_path(incoming)

        expect(response.body).to include("Day 1 completed in prior training")
      end

      it "shows the source-financials summary beside the payment card for a transferred-in reg" do
        paid_event = create(:event, cost_cents: 10_000)
        source = create(:event_registration, event: paid_event, status: "transferred_out")
        create(:allocation, source: create(:payment, person: source.registrant, amount_cents: 4_000, amount_cents_remaining: 4_000),
               allocatable: source, amount: 4_000)
        scholarship = create(:scholarship, recipient: source.registrant, amount_cents: 6_000)
        create(:allocation, source: scholarship, allocatable: source, amount: 6_000)
        incoming = create(:event_registration, event: new_event, transferred_from_registration: source)

        get edit_event_registration_path(incoming)

        # The distinct read-only summary, linking back to the source reg's sections.
        expect(response.body).to include("Financials on the original registration")
        expect(response.body).to include("#{edit_event_registration_path(source)}#allocations-card")
        expect(response.body).to include("#{edit_event_registration_path(source)}#scholarship-card")
        # Designated a scholarship recipient, linking to the actual award record.
        expect(response.body).to include("Scholarship recipient")
        expect(response.body).to include(edit_scholarship_path(scholarship))
        # The balance is payable here, so its payment card shows, and so does the
        # scholarship card, to award more on top of the original.
        expect(response.body).to include("Registration payments and allocations")
        expect(response.body).to include("name=\"event_registration[intends_to_pay]\"")
        expect(response.body).to include("name=\"event_registration[scholarship_requested]\"")
      end

      it "saves intends to pay on a transferred-in reg" do
        source = create(:event_registration, event: create(:event, cost_cents: 10_000), status: "transferred_out")
        incoming = create(:event_registration, event: new_event, registrant: source.registrant,
          transferred_from_registration: source)

        patch event_registration_path(incoming), params: { event_registration: { intends_to_pay: "1" } }

        expect(incoming.reload).to be_intends_to_pay
        expect(incoming.payment_access_granted?).to be(true)
      end

      it "still offers the editable scholarship card when the source had no scholarship (#1944)" do
        source = create(:event_registration, event: create(:event, cost_cents: 10_000), status: "transferred_out")
        incoming = create(:event_registration, event: create(:event, cost_cents: 10_000),
          registrant: source.registrant, transferred_from_registration: source)

        get edit_event_registration_path(incoming)

        # Source had no scholarship, so an admin can award one on this registration.
        expect(response.body).to include("name=\"event_registration[scholarship_requested]\"")
      end

      it "summarizes the source's CE payment on a transferred-in reg (#1944)" do
        source = create(:event_registration, event: create(:event, ce_hours_offered: 6), status: "transferred_out")
        ce = create(:continuing_education_registration, event_registration: source, cost_cents: 8_800,
          professional_license: create(:professional_license, person: source.registrant), skip_event_defaults: true)
        create(:allocation, source: create(:payment, person: source.registrant, amount_cents: 8_800, amount_cents_remaining: 8_800),
          allocatable: ce, amount: 8_800)
        incoming = create(:event_registration, event: new_event, transferred_from_registration: source)

        get edit_event_registration_path(incoming)

        expect(response.body).to include("CE payment")
        expect(response.body).to include("$88")
      end

      it "notes no CE payment on a transferred-in reg whose source had no CE (#1944)" do
        source = create(:event_registration, event: event, status: "transferred_out")
        incoming = create(:event_registration, event: new_event, transferred_from_registration: source)

        get edit_event_registration_path(incoming)

        expect(response.body).to include("CE payment")
        expect(response.body).to include("No CE")
      end
    end

    describe "PATCH /event_registrations/:id" do
      it "can update registration" do
        patch event_registration_path(existing_registration),
              params: { event_registration: { event_id: new_event.id } }

        # No explicit return_to: admins land back on the management roster,
        # scrolled to and highlighting the row they just edited, not the public
        # registration show.
        expect(response).to redirect_to(
          registrants_event_path(new_event, anchor: "registrant-row-#{existing_registration.id}", highlight: existing_registration.id)
        )
        expect(existing_registration.reload.event_id).to eq(new_event.id)
      end

      it "removes a linked organization when the last chip is unchecked" do
        organization = create(:organization)
        existing_registration.organizations << organization

        patch event_registration_path(existing_registration),
              params: { event_registration: { organization_ids: [ "" ] } }

        expect(existing_registration.reload.organizations).to be_empty
      end

      context "when connecting an organization on a facilitator training" do
        let(:event) { create(:event, title: "On-demand training", facilitator_training: true, on_demand: true) }
        let(:organization) { create(:organization) }

        def connect_organization
          patch event_registration_path(existing_registration),
                params: { event_registration: { organization_ids: [ "", organization.id.to_s ] } }
        end

        def affiliation_rows
          regular_user.person.affiliations.where(organization: organization).map { |a| [ a.type, a.title ] }
        end

        def submit_position(answer)
          reg_form = create(:form)
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          field = create(:form_field, form: reg_form, field_identifier: FormField::ORGANIZATION_POSITION_FIELD_IDENTIFIER)
          create(:form_answer, form_submission: submission, form_field: field, submitted_answer: answer)
        end

        it "records the submitted position as a job, with no facilitator affiliation before Attended" do
          submit_position("Counselor")

          connect_organization

          expect(existing_registration.reload.organizations).to contain_exactly(organization)
          expect(affiliation_rows).to contain_exactly([ "job", "Counselor" ])
        end

        it "records an untitled job when the form gave no position" do
          submit_position("")

          connect_organization

          expect(affiliation_rows).to contain_exactly([ "job", nil ])
        end

        it "makes an Attended registrant a facilitator there, like the linking editor" do
          existing_registration.update_columns(status: "attended")
          submit_position("Counselor")

          connect_organization

          expect(affiliation_rows).to contain_exactly([ "job", "Counselor" ], [ "facilitator", nil ])
        end

        it "leaves orgs that were already connected alone" do
          existing_registration.organizations << organization

          expect {
            patch event_registration_path(existing_registration),
                  params: { event_registration: { organization_ids: [ "", organization.id.to_s ], expected_payment_method: "Check" } }
          }.not_to change { regular_user.person.affiliations.count }
        end
      end

      it "returns to the attendance report after saving when opened from it" do
        patch event_registration_path(existing_registration, return_to: "attendance"),
              params: { event_registration: { expected_payment_method: "Check" } }

        expect(response).to redirect_to(attendance_event_path(existing_registration.event))
      end

      it "returns to the bulk payment tray after saving when opened from it" do
        patch event_registration_path(existing_registration),
              params: { return_to: "bulk_payments", event_registration: { expected_payment_method: "Check" } }

        expect(response).to redirect_to(bulk_payments_event_path(existing_registration.event))
      end

      it "shows a timesheets eyebrow when opened from the attendance report" do
        get edit_event_registration_path(existing_registration, return_to: "attendance")

        expect(response.body).to include("Timesheets")
        expect(response.body).to include(attendance_event_path(existing_registration.event))
      end

      it "sets the shout-out flag and stores the shout-out text on the registrant" do
        patch event_registration_path(existing_registration),
              params: { event_registration: {
                shoutout: "1",
                registrant_attributes: { id: existing_registration.registrant_id, shoutout_text: "Grateful to bring art to survivors." }
              } }

        expect(existing_registration.reload.shoutout).to be(true)
        expect(existing_registration.registrant.reload.shoutout_text).to eq("Grateful to bring art to survivors.")
      end

      it "returns to the recipients page shout-outs section when return_to is recipients" do
        patch event_registration_path(existing_registration),
              params: { return_to: "recipients", event_registration: { shoutout: "1" } }

        expect(response).to redirect_to(recipients_event_path(existing_registration.event, anchor: "shout-outs"))
      end

      it "records an admin-set expected payment method even when the form was never filled out" do
        patch event_registration_path(existing_registration),
              params: { event_registration: { expected_payment_method: "Check" } }

        expect(existing_registration.reload.expected_payment_method).to eq("Check")
      end

      it "clears the expected payment method when set back to not specified" do
        existing_registration.update!(expected_payment_method: "Check")

        patch event_registration_path(existing_registration),
              params: { event_registration: { expected_payment_method: "" } }

        expect(existing_registration.reload.expected_payment_method).to be_blank
      end

      it "flags that someone else will pay when the toggle is on" do
        patch event_registration_path(existing_registration),
              params: { event_registration: { someone_else_will_pay: "1" } }

        expect(existing_registration.reload.someone_else_will_pay).to be(true)
      end

      it "redirects to the transfer screen when newly marked transferred out" do
        patch event_registration_path(existing_registration),
              params: { event_registration: { status: "transferred_out" } }

        expect(response).to redirect_to(transfer_event_registration_path(existing_registration, return_to: nil))
      end

      it "also redirects when the status is flipped via the inline (Turbo) badge" do
        patch event_registration_path(existing_registration),
              params: { event_registration: { status: "transferred_out" } },
              as: :turbo_stream

        expect(response).to redirect_to(transfer_event_registration_path(existing_registration, return_to: nil))
      end

      it "does not redirect to the transfer screen once a destination is recorded" do
        create(:event_registration, transferred_from_registration: existing_registration)
        existing_registration.update!(status: "transferred_out")

        patch event_registration_path(existing_registration),
              params: { event_registration: { fee_note: "Settled" } }

        expect(response).not_to redirect_to(transfer_event_registration_path(existing_registration, return_to: nil))
      end
    end

    describe "a transferred-out registration is locked (#1944)" do
      let(:locked) { create(:event_registration, event: event, status: "transferred_out") }

      describe "PATCH /event_registrations/:id (the full edit form)" do
        it "ignores locked fields but still saves comments, and warns" do
          patch event_registration_path(locked), params: { event_registration: {
            status: "attended",
            shoutout: "1",
            scholarship_requested: "1",
            intends_to_pay: "1",
            comments_attributes: { "0" => { topic: "note", body: "A new comment" } }
          } }

          locked.reload
          expect(locked.status).to eq("transferred_out")
          expect(locked).not_to be_shoutout
          expect(locked).not_to be_scholarship_requested
          expect(locked).not_to be_intends_to_pay
          expect(locked.comments.map(&:body)).to include("A new comment")
          expect(flash[:alert]).to match(/transferred out/i)
        end

        it "saves comments cleanly with no warning when only comments change" do
          patch event_registration_path(locked), params: { event_registration: {
            comments_attributes: { "0" => { topic: "note", body: "Just a comment" } }
          } }

          expect(locked.reload.comments.map(&:body)).to include("Just a comment")
          expect(flash[:alert]).to be_blank
        end
      end

      it "blocks update_onboarding with a warning" do
        patch update_onboarding_event_registration_path(locked),
              params: { field: "completed_day_1", value: "1" }

        expect(locked.reload.completed_day_1).to be_falsey
        expect(flash[:alert]).to match(/locked/i)
      end

      it "blocks toggle_certificate_issued with a warning" do
        patch toggle_certificate_issued_event_registration_path(locked), params: { value: "1" }

        expect(locked.reload).not_to be_certificate_sent
        expect(flash[:alert]).to match(/locked/i)
      end

      it "blocks unlinking an organization with a warning" do
        org = create(:organization)
        locked.event_registration_organizations.create!(organization: org)

        delete unlink_organization_event_registration_path(locked), params: { organization_id: org.id }

        expect(locked.reload.organizations).to include(org)
        expect(flash[:alert]).to match(/locked/i)
      end

      it "shows the lock banner and wraps locked sections in a disabled fieldset" do
        get edit_event_registration_path(locked)

        expect(response.body).to include("transferred out and is locked")
        expect(response.body).to match(/<fieldset[^>]*disabled/)
        # Comments stays editable (outside any locked fieldset).
        expect(response.body).to include("Add comment")
      end
    end

    describe "transfer flow" do
      let!(:source) { create(:event_registration, event: event, status: "transferred_out") }

      describe "GET /event_registrations/:id/transfer" do
        it "offers same-format events, excluding the source and the other format" do
          # source's event defaults to on_demand: false (scheduled).
          same_format = create(:event, title: "Destination Event", published: true, on_demand: false)
          other_format = create(:event, title: "An On-Demand Event", published: true, on_demand: true)

          get transfer_event_registration_path(source)

          expect(response).to have_http_status(:success)
          expect(response.body).to include("Destination Event")
          # The source event and the opposite format aren't offered as destinations.
          expect(response.body).not_to include("<option value=\"#{event.id}\"")
          expect(response.body).not_to include("<option value=\"#{other_format.id}\"")
        end

        it "offers same-format events even when they aren't published" do
          unpublished = create(:event, title: "Unpublished Destination", published: false, on_demand: false)

          get transfer_event_registration_path(source)

          expect(response.body).to include("<option value=\"#{unpublished.id}\"")
        end

        it "offers only other on-demand events when transferring out of one" do
          on_demand = create(:event, title: "Source On-Demand", on_demand: true)
          on_demand_source = create(:event_registration, event: on_demand, status: "transferred_out")
          another_on_demand = create(:event, title: "Another On-Demand", published: true, on_demand: true)
          scheduled = create(:event, title: "A Scheduled Event", published: true, on_demand: false)

          get transfer_event_registration_path(on_demand_source)

          expect(response.body).to include("<option value=\"#{another_on_demand.id}\"")
          expect(response.body).not_to include("<option value=\"#{scheduled.id}\"")
        end

        it "spells out what happens to the data, without a transferred-in note" do
          get transfer_event_registration_path(source)

          expect(response.body).to include("What recording this transfer will do")
          expect(response.body).to include("Payments made so far stay here")
          expect(response.body).to include("copy of the linked organizations")
          expect(response.body).not_to include("came here from")
        end

        it "explains that a transferred-in registration stays as a stop" do
          origin_event = create(:event, title: "First Event")
          origin = create(:event_registration, event: origin_event, status: "transferred_out")
          middle = create(:event_registration, registrant: origin.registrant, event: event,
            status: "transferred_out", transferred_from_registration: origin)

          get transfer_event_registration_path(middle)

          expect(response.body).to include("came here from First Event")
          expect(response.body).to include("stays on record as a stop")
          expect(response.body).to include("Picking First Event undoes that transfer")
        end

        it "preselects the destination it's sent and offers no undo before the registration is transferred out" do
          source.update_columns(status: "incomplete_attendance")
          later = create(:event, title: "Later Training")

          get transfer_event_registration_path(source, destination_event_id: later.id)

          expect(Nokogiri::HTML(response.body).at_css("option[value='#{later.id}']")["selected"]).to be_present
          expect(response.body).not_to include(revert_transfer_event_registration_path(source))
        end

        it "describes linking the registration they already have at the preselected training" do
          source.update_columns(status: "incomplete_attendance")
          later = create(:event, title: "Later Training")
          create(:event_registration, registrant: source.registrant, event: later)

          get transfer_event_registration_path(source, destination_event_id: later.id)

          expect(response.body).to include("Transferring out of")
          expect(response.body).to include("Linked to their existing registration — keeps its status and days")
          expect(response.body).not_to include("Created fresh")
        end

        it "shows a sent-back registration as sent back, not as a missing destination" do
          origin = create(:event_registration, registrant: source.registrant,
            event: create(:event, title: "First Event", published: true))
          source.update_columns(returned_to_registration_id: origin.id)

          get transfer_event_registration_path(source)

          expect(response.body).to include("Sent back to")
          expect(response.body).to include(transfer_event_registration_path(origin)).or include(edit_event_registration_path(origin))
          expect(response.body).not_to include("Not recorded yet")
          expect(response.body).not_to include(revert_transfer_event_registration_path(source))
        end

        it "hides change and undo while a later transfer is recorded, pointing to it" do
          middle = create(:event_registration, registrant: source.registrant, status: "transferred_out",
            event: create(:event, title: "Second Event", published: true), transferred_from_registration: source)
          create(:event_registration, registrant: source.registrant, transferred_from_registration: middle)

          get transfer_event_registration_path(source)

          expect(response.body).to include("transferred again from Second Event")
          expect(response.body).to include(transfer_event_registration_path(middle))
          expect(response.body).not_to include(revert_transfer_event_registration_path(source))
        end
      end

      describe "POST /event_registrations/:id/process_transfer" do
        let(:destination_event) { create(:event, published: true) }

        it "creates the incoming registration linked back to the source" do
          expect {
            post process_transfer_event_registration_path(source),
                 params: { destination_event_id: destination_event.id }
          }.to change(EventRegistration, :count).by(1)

          incoming = EventRegistration.find_by(registrant: source.registrant, event: destination_event)
          expect(incoming.transferred_from_registration).to eq(source)
          expect(incoming.status).to eq("registered")
          expect(response).to redirect_to(edit_event_registration_path(incoming))
        end

        it "links an existing registration on the destination event instead of duplicating" do
          existing = create(:event_registration, registrant: source.registrant, event: destination_event)

          expect {
            post process_transfer_event_registration_path(source),
                 params: { destination_event_id: destination_event.id }
          }.not_to change(EventRegistration, :count)

          expect(existing.reload.transferred_from_registration).to eq(source)
        end

        it "refuses to link an existing registration on the destination event that holds its own money" do
          existing = create(:event_registration, registrant: source.registrant, event: destination_event)
          create(:allocation, allocatable: existing, amount: 500,
            source: create(:payment, person: source.registrant, amount_cents: 500, amount_cents_remaining: 500))

          post process_transfer_event_registration_path(source),
               params: { destination_event_id: destination_event.id }

          expect(existing.reload.transferred_from_registration).to be_nil
          expect(response).to redirect_to(transfer_event_registration_path(source))
          expect(flash[:alert]).to include("already has a registration")
        end

        it "refuses to link an existing registration that another transfer already points at" do
          other_source = create(:event_registration, registrant: source.registrant, status: "transferred_out")
          existing = create(:event_registration, registrant: source.registrant, event: destination_event,
            transferred_from_registration: other_source)

          post process_transfer_event_registration_path(source),
               params: { destination_event_id: destination_event.id }

          expect(existing.reload.transferred_from_registration).to eq(other_source)
          expect(flash[:alert]).to include("already has a registration")
        end

        it "copies the source registration's linked organizations onto the new reg" do
          org = create(:organization)
          source.event_registration_organizations.create!(organization: org)

          post process_transfer_event_registration_path(source),
               params: { destination_event_id: destination_event.id }

          incoming = EventRegistration.find_by(registrant: source.registrant, event: destination_event)
          expect(incoming.organizations).to include(org)
          # Org context is copied, not moved — the source keeps its own link.
          expect(source.reload.organizations).to include(org)
        end

        it "carries each copied org link's pinned submission forward" do
          org = create(:organization)
          submission = create(:form_submission, person: source.registrant, event: source.event)
          source.event_registration_organizations.create!(organization: org, form_submission: submission)

          post process_transfer_event_registration_path(source),
               params: { destination_event_id: destination_event.id }

          incoming = EventRegistration.find_by(registrant: source.registrant, event: destination_event)
          expect(incoming.event_registration_organizations.find_by(organization: org).form_submission).to eq(submission)
        end

        it "copies the registrant's progress fields (days, payment method, buddy, feature/shout-out) forward" do
          source.update!(completed_day_1: true, expected_payment_method: "Check",
            someone_else_will_pay: true, shoutout: true)

          post process_transfer_event_registration_path(source),
               params: { destination_event_id: destination_event.id }

          incoming = EventRegistration.find_by(registrant: source.registrant, event: destination_event)
          expect(incoming).to have_attributes(
            completed_day_1: true, expected_payment_method: "Check",
            someone_else_will_pay: true, shoutout: true
          )
        end

        it "marks a still-partial registration transferred out, keeping Partial as its earlier outcome" do
          source.update_columns(status: "incomplete_attendance")

          post process_transfer_event_registration_path(source),
               params: { destination_event_id: destination_event.id }

          expect(source.reload).to have_attributes(status: "transferred_out", status_before_transfer: "incomplete_attendance")
          expect(source.pre_transfer_outcome_label).to eq("Partial")
        end

        it "keeps the days an existing destination registration already has" do
          two_day = create(:event, start_date: 3.months.from_now, end_date: 3.months.from_now + 1.day)
          source.update_columns(completed_day_1: true)
          existing = create(:event_registration, registrant: source.registrant, event: two_day,
            status: "attended", completed_day_2: true)

          post process_transfer_event_registration_path(source), params: { destination_event_id: two_day.id }

          expect(existing.reload).to have_attributes(completed_day_1: true, completed_day_2: true, status: "attended")
        end

        it "moves a pending scholarship request to the new registration" do
          source.update!(scholarship_requested: true)

          post process_transfer_event_registration_path(source),
               params: { destination_event_id: destination_event.id }

          incoming = EventRegistration.find_by(registrant: source.registrant, event: destination_event)
          expect(incoming).to be_scholarship_requested
        end

        it "compresses carried days and flags the mismatch when the source had more days than the destination" do
          # Mid-month so the month_year asserted below reads the same in UTC and the request's Pacific zone.
          starts = 1.month.from_now.change(day: 15, hour: 12)
          three_day = create(:event, published: true, start_date: starts, end_date: starts + 2.days)
          one_day = create(:event, published: true, start_date: starts, end_date: starts)
          big_source = create(:event_registration, event: three_day, status: "transferred_out",
            completed_day_1: true, completed_day_2: true, completed_day_3: true)

          post process_transfer_event_registration_path(big_source),
               params: { destination_event_id: one_day.id }

          incoming = EventRegistration.find_by(registrant: big_source.registrant, event: one_day)
          expect(incoming.completed_day_1).to be(true)

          get edit_event_registration_path(incoming)
          expect(response.body).to include("had more days than this event")
          expect(response.body).to include(three_day.decorate.month_year)
        end

        it "keeps the middle registration as a stop when a transferred-in registrant transfers again" do
          original = create(:event_registration, status: "transferred_out")
          middle = create(:event_registration, registrant: original.registrant,
            status: "transferred_out", transferred_from_registration: original)

          expect {
            post process_transfer_event_registration_path(middle),
                 params: { destination_event_id: destination_event.id }
          }.to change(EventRegistration, :count).by(1)

          final = EventRegistration.find_by(registrant: middle.registrant, event: destination_event)
          expect(final.transferred_from_registration).to eq(middle)
          expect(middle.reload.transferred_from_registration).to eq(original)
          expect(original.reload.transferred_to_registration).to eq(middle)
          expect(response).to redirect_to(edit_event_registration_path(final))
        end

        it "leaves money and comments on the middle registration, with the balance read across every stop" do
          original_event = create(:event, cost_cents: 10_000)
          original = create(:event_registration, event: original_event, status: "transferred_out")
          middle = create(:event_registration, registrant: original.registrant,
            status: "transferred_out", transferred_from_registration: original)
          allocation = create(:allocation, allocatable: middle, amount: 4_000,
            source: create(:payment, person: original.registrant, amount_cents: 4_000, amount_cents_remaining: 4_000))
          comment = create(:comment, commentable: middle)

          post process_transfer_event_registration_path(middle),
               params: { destination_event_id: destination_event.id }

          final = EventRegistration.find_by(registrant: middle.registrant, event: destination_event)
          expect(allocation.reload.allocatable).to eq(middle)
          expect(comment.reload.commentable).to eq(middle)
          expect(final.cost_cents).to eq(10_000)
          expect(final.allocations_sum).to eq(4_000)
        end

        it "carries intends to pay from the middle registration onto the new one" do
          original = create(:event_registration, status: "transferred_out")
          middle = create(:event_registration, registrant: original.registrant, intends_to_pay: true,
            status: "transferred_out", transferred_from_registration: original)

          post process_transfer_event_registration_path(middle),
               params: { destination_event_id: destination_event.id }

          expect(EventRegistration.find_by(registrant: middle.registrant, event: destination_event)).to be_intends_to_pay
        end

        it "undoes the transfer when sent back to the previous stop, keeping the later registration" do
          origin_event = create(:event, published: true)
          person = create(:person)
          origin = create(:event_registration, registrant: person, event: origin_event, status: "attended")
          origin.update!(status: "transferred_out")
          middle = create(:event_registration, registrant: person,
            status: "transferred_out", transferred_from_registration: origin)
          allocation = create(:allocation, allocatable: middle, amount: 500,
            source: create(:payment, person: person, amount_cents: 500, amount_cents_remaining: 500))

          expect {
            post process_transfer_event_registration_path(middle),
                 params: { destination_event_id: origin_event.id }
          }.not_to change(EventRegistration, :count)

          origin.reload
          expect(origin.status).to eq("attended")
          expect(origin.status_before_transfer).to be_nil
          expect(origin.transferred_to_registration).to be_nil
          expect(middle.reload).to have_attributes(status: "transferred_out", transferred_from_registration_id: nil,
            returned_to_registration_id: origin.id)
          expect(allocation.reload.allocatable).to eq(origin)
          expect(response).to redirect_to(edit_event_registration_path(origin))
        end

        it "refuses to transfer a registration that was sent back" do
          origin = create(:event_registration, registrant: source.registrant, event: create(:event, published: true))
          source.update_columns(returned_to_registration_id: origin.id)

          post process_transfer_event_registration_path(source), params: { destination_event_id: destination_event.id }

          expect(flash[:alert]).to include("was sent back to")
          expect(EventRegistration.exists?(registrant: source.registrant, event: destination_event)).to be(false)
        end

        it "reuses a sent-back registration when the origin transfers to its event again" do
          origin = create(:event_registration, registrant: source.registrant, event: create(:event, published: true),
            status: "transferred_out")
          source.update_columns(returned_to_registration_id: origin.id, status_before_transfer: "registered")

          post process_transfer_event_registration_path(origin), params: { destination_event_id: source.event_id }

          expect(source.reload).to have_attributes(transferred_from_registration_id: origin.id,
            returned_to_registration_id: nil, status: "registered", status_before_transfer: nil)
        end

        it "refuses to send someone back past the previous stop" do
          origin_event = create(:event, published: true)
          person = create(:person)
          origin = create(:event_registration, registrant: person, event: origin_event, status: "transferred_out")
          middle = create(:event_registration, registrant: person, status: "transferred_out", transferred_from_registration: origin)
          latest = create(:event_registration, registrant: person, status: "transferred_out", transferred_from_registration: middle)

          post process_transfer_event_registration_path(latest), params: { destination_event_id: origin_event.id }

          expect(response).to redirect_to(transfer_event_registration_path(latest))
          expect(flash[:alert]).to include("one stop at a time")
          expect(middle.reload.transferred_from_registration).to eq(origin)
        end

        it "refuses to change the destination while a later transfer is recorded" do
          middle = create(:event_registration, registrant: source.registrant, status: "transferred_out",
            event: create(:event, published: true), transferred_from_registration: source)
          create(:event_registration, registrant: source.registrant, transferred_from_registration: middle)

          post process_transfer_event_registration_path(source), params: { destination_event_id: destination_event.id }

          expect(flash[:alert]).to include("Undo the later transfer first")
          expect(middle.reload.transferred_from_registration).to eq(source)
        end

        it "sends the admin back to pick an event when none was chosen" do
          post process_transfer_event_registration_path(source)

          expect(response).to redirect_to(transfer_event_registration_path(source))
        end

        it "rejects a destination of the wrong format, even when posted directly" do
          # source's event is scheduled (on_demand: false); an on-demand destination
          # is off-format and blocked at the endpoint, not just hidden in the picker.
          off_format = create(:event, published: true, on_demand: true)

          expect {
            post process_transfer_event_registration_path(source),
                 params: { destination_event_id: off_format.id }
          }.not_to change(EventRegistration, :count)

          expect(response).to redirect_to(transfer_event_registration_path(source))
          expect(flash[:alert]).to include("scheduled event")
        end

        it "splits the source reg's CE into a paid stub and a live record on the destination" do
          license = create(:professional_license, person: source.registrant)
          ce = create(:continuing_education_registration, event_registration: source,
                professional_license: license, hours: 6, cost_cents: 10_000, skip_event_defaults: true)
          create(:allocation, source: create(:payment, type: "CashPayment", amount_cents: 4_000, amount_cents_remaining: nil),
                 allocatable: ce, amount: 4_000)

          post process_transfer_event_registration_path(source),
               params: { destination_event_id: destination_event.id }

          incoming = EventRegistration.find_by(registrant: source.registrant, event: destination_event)

          # Source keeps a paid, zero-hours stub (cost = the $40 already paid there).
          ce.reload
          expect(ce.hours).to eq(0)
          expect(ce.cost_cents).to eq(4_000)
          expect(ce.remaining_cost).to eq(0)

          # Destination gets a live record: the full hours and the $60 balance left.
          dest_ce = incoming.continuing_education_registrations.sole
          expect(dest_ce.hours).to eq(6)
          expect(dest_ce.cost_cents).to eq(6_000)
          expect(dest_ce.professional_license).to eq(license)
          expect(dest_ce).to be_transfer_created
        end

        it "splits the middle reg's CE, leaving its paid stub there, when a transferred-in registrant transfers again" do
          original = create(:event_registration, status: "transferred_out")
          license = create(:professional_license, person: original.registrant)
          middle = create(:event_registration, registrant: original.registrant,
            status: "transferred_out", transferred_from_registration: original)
          middle_ce = create(:continuing_education_registration, event_registration: middle,
            professional_license: license, hours: 6, cost_cents: 6_000, skip_event_defaults: true)

          post process_transfer_event_registration_path(middle),
               params: { destination_event_id: destination_event.id }

          final = EventRegistration.find_by(registrant: middle.registrant, event: destination_event)
          expect(middle_ce.reload).to have_attributes(event_registration_id: middle.id, hours: 0)
          expect(final.continuing_education_registrations.sum(:hours)).to eq(6)
        end

        it "re-points a completed transfer, unlinking the old destination" do
          first_dest = create(:event, published: true, title: "First Dest")
          second_dest = create(:event, published: true, title: "Second Dest")
          old_destination = create(:event_registration, registrant: source.registrant,
            event: first_dest, transferred_from_registration: source)

          post process_transfer_event_registration_path(source),
               params: { destination_event_id: second_dest.id }

          expect(old_destination.reload.transferred_from_registration).to be_nil
          new_destination = EventRegistration.find_by(registrant: source.registrant, event: second_dest)
          expect(new_destination.transferred_from_registration).to eq(source)
        end

        it "moves money paid on the old destination back to the source when re-pointing" do
          old_destination = create(:event_registration, registrant: source.registrant,
            event: create(:event, published: true), transferred_from_registration: source)
          allocation = create(:allocation, allocatable: old_destination, amount: 500,
            source: create(:payment, person: source.registrant, amount_cents: 500, amount_cents_remaining: 500))

          post process_transfer_event_registration_path(source),
               params: { destination_event_id: create(:event, published: true).id }

          new_destination = EventRegistration.find_by(transferred_from_registration: source)
          expect(allocation.reload.allocatable).to eq(source)
          expect(new_destination.allocations_sum).to eq(500)
        end

        describe "the facilitator affiliation (ADR-0003 D6d)" do
          let(:org) { create(:organization) }
          let(:training) { create(:event, published: true, facilitator_training: true) }

          def facilitator_row_for(registration)
            create(:affiliation, person: registration.registrant, organization: org, type: "facilitator",
                                 start_date: registration.event.starts_on, event_registration: registration)
          end

          it "moves the row the source created to the destination training" do
            source.event_registration_organizations.create!(organization: org)
            row = facilitator_row_for(source)

            post process_transfer_event_registration_path(source), params: { destination_event_id: training.id }

            incoming = EventRegistration.find_by(registrant: source.registrant, event: training)
            expect(row.reload).to have_attributes(event_registration_id: incoming.id, start_date: training.starts_on)
          end

          it "carries a middle registration's row on to the next one" do
            original = create(:event_registration, status: "transferred_out")
            middle = create(:event_registration, registrant: original.registrant,
              status: "transferred_out", transferred_from_registration: original)
            middle.event_registration_organizations.create!(organization: org)
            row = facilitator_row_for(middle)

            post process_transfer_event_registration_path(middle), params: { destination_event_id: training.id }

            final = EventRegistration.find_by(registrant: middle.registrant, event: training)
            expect(row.reload.event_registration_id).to eq(final.id)
          end
        end
      end

      describe "GET /event_registrations/:id/transfer (manage hub)" do
        it "offers change-destination and undo controls" do
          get transfer_event_registration_path(source)

          expect(response.body).to include("Manage transfer")
          expect(response.body).to include("Record the destination event")
          expect(response.body).to include(revert_transfer_event_registration_path(source))
        end

        it "frames it as change + undo once a destination is recorded" do
          destination_event = create(:event, published: true)
          create(:event_registration, registrant: source.registrant, event: destination_event,
            transferred_from_registration: source)

          get transfer_event_registration_path(source)

          expect(response.body).to include("Change the destination event")
          expect(response.body).to include("Undo transfer")
        end
      end

      describe "PATCH /event_registrations/:id/update_status_before_transfer" do
        it "saves the status and leaves the transfer and its money alone" do
          source.update_columns(status_before_transfer: nil)
          destination = create(:event_registration, registrant: source.registrant, event: create(:event, cost_cents: 10_000),
            status: "attended", transferred_from_registration: source)
          source.event.update!(cost_cents: 10_000)
          allocation = create(:allocation, source: create(:payment, amount_cents: 10_000, amount_cents_remaining: 10_000),
            allocatable: destination.reload, amount: 10_000)

          patch update_status_before_transfer_event_registration_path(source),
                params: { status_before_transfer: "incomplete_attendance", return_to: "registrants" }

          expect(response).to redirect_to(transfer_event_registration_path(source, return_to: "registrants"))
          expect(source.reload).to have_attributes(status: "transferred_out", status_before_transfer: "incomplete_attendance")
          expect(source.pre_transfer_outcome_label).to eq("Partial")
          expect(destination.reload).to have_attributes(status: "attended", transferred_from_registration_id: source.id)
          expect(allocation.reload.allocatable).to eq(destination)
        end

        it "saves cancelled without sending a cancellation email" do
          expect {
            patch update_status_before_transfer_event_registration_path(source), params: { status_before_transfer: "cancelled" }
          }.not_to change(Notification, :count)
          expect(source.reload).to have_attributes(status: "transferred_out", status_before_transfer: "cancelled")
        end

        it "rejects a status that isn't one of the choices" do
          expect {
            patch update_status_before_transfer_event_registration_path(source), params: { status_before_transfer: "attended" }
          }.not_to change { source.reload.status_before_transfer }
          expect(flash[:alert]).to eq("Select a status.")
        end

        it "rejects a registration that isn't transferred out" do
          registered = create(:event_registration, event: event)

          patch update_status_before_transfer_event_registration_path(registered), params: { status_before_transfer: "no_show" }

          expect(registered.reload).to have_attributes(status: "registered", status_before_transfer: nil)
        end

        it "shows the saved status on the transfer page, treating a blank as registered" do
          source.update_columns(status_before_transfer: "no_show")
          get transfer_event_registration_path(source)
          expect(Capybara.string(response.body)).to have_select("Status", selected: "No show", options: [ "Registered", "Partial", "No show", "Cancelled" ])

          source.update_columns(status_before_transfer: nil)
          get transfer_event_registration_path(source)
          expect(Capybara.string(response.body)).to have_select("Status", selected: "Registered")
        end

        it "shows a saved status outside the choices without offering it" do
          source.update_columns(status_before_transfer: "attended")
          get transfer_event_registration_path(source)

          select = Capybara.string(response.body).find_field("Status")
          expect(select).to have_css("option[selected][disabled]", text: "Attended")
        end

        it "leaves the field off until the registration is transferred out" do
          registered = create(:event_registration, event: event)
          get transfer_event_registration_path(registered)
          expect(Capybara.string(response.body)).to have_no_field("Status")
        end
      end

      describe "PATCH /event_registrations/:id/revert_transfer" do
        it "undoes a pending transfer, restoring the status" do
          patch revert_transfer_event_registration_path(source)

          expect(source.reload.status).to eq("registered")
          expect(response).to redirect_to(edit_event_registration_path(source))
        end

        it "moves the facilitator affiliation back to the source when the transfer is undone" do
          org = create(:organization)
          source.event_registration_organizations.create!(organization: org)
          training = create(:event, published: true, facilitator_training: true)
          row = create(:affiliation, person: source.registrant, organization: org, type: "facilitator",
                                     start_date: source.event.starts_on, event_registration: source)
          post process_transfer_event_registration_path(source), params: { destination_event_id: training.id }

          patch revert_transfer_event_registration_path(source)

          expect(row.reload).to have_attributes(event_registration_id: source.id, start_date: source.event.starts_on)
        end

        it "undoes a completed transfer, unlinking the destination and restoring the source" do
          destination_event = create(:event, published: true)
          destination = create(:event_registration, registrant: source.registrant,
            event: destination_event, transferred_from_registration: source)

          patch revert_transfer_event_registration_path(source)

          expect(source.reload.status).to eq("registered")
          expect(EventRegistration.exists?(destination.id)).to be(true)
          expect(destination.reload.transferred_from_registration).to be_nil
        end

        it "takes back the scholarship request the transfer moved onto the destination" do
          source.update!(scholarship_requested: true)
          destination = create(:event_registration, registrant: source.registrant, event: create(:event, published: true),
            transferred_from_registration: source, scholarship_requested: true)

          patch revert_transfer_event_registration_path(source)

          expect(destination.reload).not_to be_scholarship_requested
          expect(source.reload).to be_scholarship_requested
        end

        it "moves money paid on the destination back to the source" do
          destination = create(:event_registration, registrant: source.registrant, event: create(:event, published: true),
            transferred_from_registration: source)
          payment = create(:allocation, allocatable: destination, amount: 500,
            source: create(:payment, person: source.registrant, amount_cents: 500, amount_cents_remaining: 500))

          patch revert_transfer_event_registration_path(source)

          expect(payment.reload.allocatable).to eq(source)
          expect(destination.reload.allocations_sum).to eq(0)
        end

        it "moves a scholarship awarded on the destination back to the source, with the request" do
          source.update!(scholarship_requested: true)
          destination = create(:event_registration, registrant: source.registrant, event: create(:event, published: true),
            transferred_from_registration: source, scholarship_requested: true)
          award = create(:allocation, source: create(:scholarship, recipient: source.registrant), allocatable: destination, amount: 1)

          patch revert_transfer_event_registration_path(source)

          expect(award.reload.allocatable).to eq(source)
          expect(destination.reload).not_to be_scholarship_requested
        end

        it "refuses to undo a registration that was sent back" do
          origin = create(:event_registration, registrant: source.registrant, event: create(:event, published: true))
          source.update_columns(returned_to_registration_id: origin.id)

          patch revert_transfer_event_registration_path(source)

          expect(flash[:alert]).to include("was sent back to")
          expect(source.reload.status).to eq("transferred_out")
        end

        it "refuses to undo while a later transfer is recorded" do
          middle = create(:event_registration, registrant: source.registrant, status: "transferred_out",
            event: create(:event, published: true), transferred_from_registration: source)
          create(:event_registration, registrant: source.registrant, transferred_from_registration: middle)

          patch revert_transfer_event_registration_path(source)

          expect(flash[:alert]).to include("Undo the later transfer first")
          expect(source.reload.status).to eq("transferred_out")
          expect(middle.reload.transferred_from_registration).to eq(source)
        end

        it "undoes a chain one stop at a time, merging CE back onto the origin" do
          person = create(:person)
          license = create(:professional_license, person: person)
          origin = create(:event, cost_cents: 10_000)
          mid = create(:event, published: true, cost_cents: 10_000)
          final = create(:event, published: true, cost_cents: 10_000)

          a = create(:event_registration, registrant: person, event: origin, status: "attended")
          create(:continuing_education_registration, event_registration: a,
            professional_license: license, hours: 6, cost_cents: 10_000)
          a.update!(status: "transferred_out")

          post process_transfer_event_registration_path(a), params: { destination_event_id: mid.id }
          b = EventRegistration.find_by(registrant: person, event: mid)
          b.update!(status: "transferred_out")
          post process_transfer_event_registration_path(b), params: { destination_event_id: final.id }
          c = EventRegistration.find_by(registrant: person, event: final)
          expect(c.transferred_from_registration).to eq(b)

          patch revert_transfer_event_registration_path(b)
          patch revert_transfer_event_registration_path(a)

          expect(a.reload.status).to eq("attended")
          expect(a.continuing_education_registrations.sum(:hours)).to eq(6)
          expect(ContinuingEducationRegistration.where(event_registration_id: [ b.id, c.id ]).sum(:hours)).to eq(0)
        end
      end
    end

    describe "PATCH /event_registrations/:id scholarship handling" do
      def link_scholarship(registration, amount_cents:, tasks_completed: false)
        scholarship = Scholarship.new(recipient: registration.registrant, amount_cents: amount_cents, tasks_completed: tasks_completed)
        scholarship.build_allocation(allocatable: registration, amount: amount_cents)
        scholarship.save!
        scholarship
      end

      def unrequest(registration)
        patch event_registration_path(registration),
              params: { event_registration: { scholarship_requested: "0" } }
      end

      it "never creates a scholarship from the requested checkbox" do
        expect {
          patch event_registration_path(existing_registration),
                params: { event_registration: { scholarship_requested: "1" } }
        }.not_to change(Scholarship, :count)

        expect(existing_registration.reload.scholarship_requested).to be(true)
      end

      it "keeps a funded scholarship when unrequested" do
        existing_registration.update!(scholarship_requested: true)
        link_scholarship(existing_registration, amount_cents: 1000)

        expect { unrequest(existing_registration) }
          .not_to change { existing_registration.scholarships.count }
      end

      it "zeroes a funded scholarship when the status is set to cancelled" do
        scholarship = link_scholarship(existing_registration, amount_cents: 1000)

        patch event_registration_path(existing_registration),
              params: { event_registration: { status: "cancelled" } }

        expect(existing_registration.reload.status).to eq("cancelled")
        expect(scholarship.reload.amount_cents).to eq(0)
      end
    end

    describe "PATCH /event_registrations/:id logging a notification" do
      it "creates a manual notification log from nested attributes" do
        expect {
          patch event_registration_path(existing_registration), params: {
            event_registration: {
              notifications_attributes: { "0" => { channel: "phone", email_subject: "Left a voicemail" } }
            }
          }
        }.to change { existing_registration.notifications.count }.by(1)

        notification = existing_registration.notifications.order(:created_at).last
        expect(notification.channel).to eq("phone")
        expect(notification.kind).to eq("manual_log")
        expect(notification.email_subject).to eq("Left a voicemail")
        expect(notification.recipient_email).to eq(existing_registration.registrant.preferred_email)
      end

      it "ignores a blank notification with no note" do
        expect {
          patch event_registration_path(existing_registration), params: {
            event_registration: {
              notifications_attributes: { "0" => { channel: "email", email_subject: "" } }
            }
          }
        }.not_to change(Notification, :count)
      end

      it "edits an existing logged notification in place" do
        note = create(:notification, noticeable: existing_registration,
                                     recipient_email: existing_registration.registrant.preferred_email,
                                     channel: "phone", email_subject: "Left a voicemail",
                                     kind: "manual_log", recipient_role: "person", notification_type: 0)

        patch event_registration_path(existing_registration), params: {
          event_registration: {
            notifications_attributes: { "0" => { id: note.id, channel: "email", email_subject: "Sent a reminder" } }
          }
        }

        note.reload
        expect(note.channel).to eq("email")
        expect(note.email_subject).to eq("Sent a reminder")
      end
    end

    describe "DELETE /event_registrations/:id" do
      it "can delete registration" do
        expect {
          delete event_registration_path(existing_registration)
        }.to change(EventRegistration, :count).by(-1)
      end

      it "refuses to delete a registration with payments on record" do
        payment = create(:payment, person: regular_user.person, amount_cents: 1000, amount_cents_remaining: nil)
        create(:allocation, source: payment, allocatable: existing_registration, amount: 1000)

        expect {
          delete event_registration_path(existing_registration)
        }.not_to change(EventRegistration, :count)

        expect(flash[:alert]).to include("can't be deleted")
      end

      it "refuses to delete a registration whose CE registration has payments" do
        ce = create(:continuing_education_registration, event_registration: existing_registration, cost_cents: 12_000)
        create(:allocation, source: create(:payment, amount_cents: 12_000, amount_cents_remaining: 12_000),
                            allocatable: ce, amount: 12_000)

        expect {
          delete event_registration_path(existing_registration)
        }.not_to change(EventRegistration, :count)

        expect(flash[:alert]).to include("can't be deleted")
      end
    end

    describe "organization linking" do
      let(:organization) { create(:organization, name: "Helping Hands") }

      describe "GET /event_registrations/:id/link_organization" do
        before do
          create(:event_registration_organization, event_registration: existing_registration, organization: organization)
        end

        # Records what the registrant "typed on the form" so the editor can show
        # the submission and compare its position to an existing affiliation title.
        def submit_form(org_name: nil, position: nil)
          reg_form = Form.find_by(name: "Reg form") || create(:form, name: "Reg form")
          create(:event_form, :registration, event: event, form: reg_form) unless event.registration_form
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          {  "organization_name" => org_name, "organization_position" => position }.each do |identifier, value|
            next if value.nil?
            field = reg_form.form_fields.find_by(field_identifier: identifier) ||
              create(:form_field, form: reg_form, field_identifier: identifier)
            create(:form_answer, form_submission: submission, form_field: field, submitted_answer: value)
          end
          submission
        end

        # Whether the <details> section whose text contains `heading` is expanded.
        def details_open?(body, heading)
          element = Nokogiri::HTML(body).css("details").find { |d| d.text.include?(heading) }
          element&.key?("open")
        end

        it "shows 'No other affiliations on record' when the person has none" do
          get link_organization_event_registration_path(existing_registration)

          expect(response.body).to include("No other affiliations on record")
        end

        it "shows only this event's submissions when another event shares the registration form" do
          reg_form = create(:form, name: "Reg form")
          field = create(:form_field, form: reg_form, field_identifier: "organization_name")
          other_event = create(:event, title: "Other Event")
          [ event, other_event ].each { |e| create(:event_form, :registration, event: e, form: reg_form) }
          this_submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          other_submission = create(:form_submission, person: regular_user.person, form: reg_form, event: other_event)
          create(:form_answer, form_submission: this_submission, form_field: field, submitted_answer: "Helping Hands")
          create(:form_answer, form_submission: other_submission, form_field: field, submitted_answer: "Other Event Agency")

          get link_organization_event_registration_path(existing_registration)

          expect(response.body).to include("Helping Hands")
          expect(response.body).not_to include("Other Event Agency")
        end

        it "reads a transferred-in registration's answers from the event it transferred from" do
          source_event = create(:event, title: "Origin Training")
          source_reg = create(:event_registration, registrant: regular_user.person, event: source_event, status: "transferred_out")
          existing_registration.update!(transferred_from_registration: source_reg)
          reg_form = create(:form, name: "Reg form")
          field = create(:form_field, form: reg_form, field_identifier: "organization_name")
          create(:event_form, :registration, event: source_event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: source_event)
          create(:form_answer, form_submission: submission, form_field: field, submitted_answer: "Origin Agency")

          get link_organization_event_registration_path(existing_registration)

          expect(response.body).to include("Origin Agency")
          expect(response.body).to include("From the original registration for Origin Training")
          expect(response.body).to include(event_registrant_submissions_path(source_event, person_id: regular_user.person.id))
        end

        it "flags a persistent discrepancy on a linked org whose saved profile differs from the submission" do
          organization.update!(name: "Acme", organization_type: "For-profit")
          reg_form = create(:form, name: "Reg form")
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          { "organization_name" => "Acme", "organization_type" => "Government agency" }.each do |identifier, value|
            field = create(:form_field, form: reg_form, field_identifier: identifier)
            create(:form_answer, form_submission: submission, form_field: field, submitted_answer: value)
          end

          get link_organization_event_registration_path(existing_registration)

          expect(response.body).to include("Form answers differ from this organization")
          expect(response.body).to include("Government agency")
          expect(response.body).to include("For-profit")
        end

        it "does not flag the submitted answers against a second org the registrant never named" do
          organization.update!(name: "Acme", organization_type: "For-profit")
          other = create(:organization, name: "Zebra Center", organization_type: "School district")
          create(:event_registration_organization, event_registration: existing_registration, organization: other)
          reg_form = create(:form, name: "Reg form")
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          { "organization_name" => "Acme", "organization_type" => "Government agency" }.each do |identifier, value|
            field = create(:form_field, form: reg_form, field_identifier: identifier)
            create(:form_answer, form_submission: submission, form_field: field, submitted_answer: value)
          end

          get link_organization_event_registration_path(existing_registration)

          # Only the linked-org cards carry an Unlink button, so this skips the
          # submission section above, which also names the submitted org.
          cards = Nokogiri::HTML(response.body).css("li").select { |li| li.text.include?("Unlink") }
          expect(cards.find { |li| li.text.include?("Zebra Center") }.text).not_to include("Government agency")
          expect(cards.find { |li| li.text.include?("Acme") }.text).to include("Government agency")
        end

        it "flags an address discrepancy on a linked org whose saved address differs from the submission" do
          organization.update!(name: "Acme")
          create(:address, addressable: organization, street_address: "1 Main St", city: "Austin", state: "TX", zip_code: "78701")
          reg_form = create(:form, name: "Reg form")
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          { "organization_name" => "Acme", "organization_street" => "1 Main St", "organization_city" => "Austin", "organization_state" => "TX",
            "organization_zip" => "78702" }.each do |identifier, value|
            field = create(:form_field, form: reg_form, field_identifier: identifier)
            create(:form_answer, form_submission: submission, form_field: field, submitted_answer: value)
          end

          get link_organization_event_registration_path(existing_registration)

          expect(response.body).to include("Address – ZIP")
          expect(response.body).to include("78702")
          expect(response.body).to include("78701")
        end

        it "shows the affiliation pill inline on the linked org, noting it has no dates" do
          create(:affiliation, person: regular_user.person, organization: organization, title: "Counselor")

          get link_organization_event_registration_path(existing_registration)

          expect(response.body).to include("Counselor (no dates)")
          expect(response.body).not_to include("Counselor (no dates) — inactive")
        end

        it "links the linked-org card to the person's edit-affiliations section, returning here on save" do
          get link_organization_event_registration_path(existing_registration)

          expect(response.body).to include(edit_person_path(regular_user.person))
          expect(response.body).to include("return_to=registration_link")
          expect(response.body).to include("event_registration_id=#{existing_registration.id}")
        end

        it "shows the start date as '(since Month YYYY)' when there is no end date" do
          create(:affiliation, person: regular_user.person, organization: organization, title: "Counselor", start_date: Date.new(2024, 3, 1))

          get link_organization_event_registration_path(existing_registration)

          expect(response.body).to include("Counselor (since March 2024)")
        end

        it "shows the date range in parens when the affiliation has an end date" do
          create(:affiliation, person: regular_user.person, organization: organization, title: "Counselor", start_date: Date.new(2024, 3, 1), end_date: Date.new(2025, 6, 1))

          get link_organization_event_registration_path(existing_registration)

          expect(response.body).to include("Counselor (March 2024 – June 2025)")
        end

        it "renders a non-facilitator affiliation title as a non-editable pill" do
          create(:affiliation, person: regular_user.person, organization: organization, title: "Counselor")

          get link_organization_event_registration_path(existing_registration)

          expect(response.body).to include("Counselor")
          expect(response.body).not_to include('name="affiliation[title]"')
        end

        it "links to the registrant's edit-affiliations section using their name, returning here on save" do
          person = regular_user.person

          get link_organization_event_registration_path(existing_registration)

          expect(response.body).to include("Edit #{person.first_name.presence || person.full_name}'s affiliations")
          expect(response.body).to include(edit_person_path(person))
          expect(response.body).to include("#affiliations")
          expect(response.body).to include("return_to=registration_link")
        end

        it "warns on Unlink that it removes the org but keeps the affiliation" do
          get link_organization_event_registration_path(existing_registration)

          confirm = Nokogiri::HTML(response.body).css("form[data-turbo-confirm]").map { |f| f["data-turbo-confirm"] }.join
          expect(confirm).to include("will NOT delete")
          expect(confirm).to include("Affiliation")
          expect(confirm).to include("edit the Person record")
        end

        it "lists affiliations for non-linked orgs under the registrant's other affiliations" do
          other_org = create(:organization, name: "Unlinked Org Co")
          create(:affiliation, person: regular_user.person, organization: other_org, title: "Board Member")

          get link_organization_event_registration_path(existing_registration)

          expect(response.body).to include("other affiliations")
          expect(response.body).to include(regular_user.person.first_name)
          expect(response.body).to include("Unlinked Org Co")
          expect(response.body).to include("Board Member")
        end

        it "shows 'Facilitator' for an active facilitator affiliation" do
          create(:affiliation, person: regular_user.person, organization: organization, type: "facilitator")

          get link_organization_event_registration_path(existing_registration)

          expect(response.body).to include("Facilitator")
          expect(response.body).not_to include("Facilitator (no dates) — inactive")
        end

        it "shows a facilitator affiliation as inactive once it has ended" do
          create(:affiliation, person: regular_user.person, organization: organization,
                               type: "facilitator", end_date: 1.month.ago.to_date)

          get link_organization_event_registration_path(existing_registration)

          expect(response.body).to include("Facilitator")
          expect(response.body).to include("inactive")
        end

        it "does not show a title-comparison badge when the affiliation title matches the submitted position" do
          create(:affiliation, person: regular_user.person, organization: organization, title: "Counselor")
          submit_form(org_name: organization.name, position: "Counselor")

          get link_organization_event_registration_path(existing_registration)

          expect(response.body).not_to include("Title differs from form")
        end

        it "does not show a title-comparison badge when a facilitator affiliation matches the submitted 'Facilitator' position" do
          create(:affiliation, person: regular_user.person, organization: organization, type: "facilitator")
          submit_form(org_name: organization.name, position: "Facilitator")

          get link_organization_event_registration_path(existing_registration)

          expect(response.body).not_to include("Title differs from form")
        end

        it "shows 'Title differs from form' when the affiliation title differs from the submitted position" do
          create(:affiliation, person: regular_user.person, organization: organization, title: "Counselor")
          submit_form(org_name: organization.name, position: "Director")

          get link_organization_event_registration_path(existing_registration)

          expect(response.body).to include("Title differs from form")
          expect(response.body).to include("Director")
        end

        it "renders the submitted form values" do
          submit_form(org_name: "Typed Agency", position: "Volunteer")

          get link_organization_event_registration_path(existing_registration)

          expect(response.body).to include("Typed Agency")
          expect(response.body).to include("Volunteer")
        end

        it "links the registration form submission to the public form view" do
          submission = submit_form(org_name: "Typed Agency")

          get link_organization_event_registration_path(existing_registration)

          expect(response.body).to include(event_registrant_submissions_path(event, person_id: existing_registration.registrant_id))
          expect(response.body).to include("#form-submission-#{submission.id}")
        end

        it "lists each registration-form submission with its own view link" do
          reg_form = Form.find_by(name: "Reg form") || create(:form, name: "Reg form")
          create(:event_form, :registration, event: event, form: reg_form) unless event.registration_form
          field = reg_form.form_fields.find_by(field_identifier: "organization_name") ||
            create(:form_field, form: reg_form, field_identifier: "organization_name")
          sub1 = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          create(:form_answer, form_submission: sub1, form_field: field, submitted_answer: "First Org")
          sub2 = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          create(:form_answer, form_submission: sub2, form_field: field, submitted_answer: "Second Org")

          get link_organization_event_registration_path(existing_registration)

          expect(response.body).to include("First Org")
          expect(response.body).to include("Second Org")
          expect(response.body).to include("#form-submission-#{sub1.id}")
          expect(response.body).to include("#form-submission-#{sub2.id}")
        end

        it "shows a Create org and link row for each distinct submitted org not in the database" do
          reg_form = Form.find_by(name: "Reg form") || create(:form, name: "Reg form")
          create(:event_form, :registration, event: event, form: reg_form) unless event.registration_form
          field = reg_form.form_fields.find_by(field_identifier: "organization_name") ||
            create(:form_field, form: reg_form, field_identifier: "organization_name")
          sub1 = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          create(:form_answer, form_submission: sub1, form_field: field, submitted_answer: "Alpha Agency")
          sub2 = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          create(:form_answer, form_submission: sub2, form_field: field, submitted_answer: "Beta Agency")

          get link_organization_event_registration_path(existing_registration)

          expect(response.body).to include("Alpha Agency")
          expect(response.body).to include("Beta Agency")
          expect(response.body.scan(%r{name="organization_name"}).size).to eq(2)
        end

        it "says no registration form was submitted when the person has no submission" do
          get link_organization_event_registration_path(existing_registration)

          expect(response.body).to include("No registration form was submitted")
        end

        it "notes that linking here also updates the registrant's affiliations" do
          get link_organization_event_registration_path(existing_registration)

          first_name = existing_registration.registrant.first_name
          expect(response.body).to include("Linking an organization here:")
          expect(response.body).to include("Links it to this registration")
          expect(response.body).to include(CGI.escapeHTML("Records it in #{first_name}'s affiliations"))
        end

        it "says no organization was submitted when the form was submitted without one" do
          submit_form

          get link_organization_event_registration_path(existing_registration)

          expect(response.body).to include("No organization was submitted on the")
          expect(response.body).not_to include("No registration form was submitted")
        end

        it "shows a 'Pending' badge next to the submitted org when nothing is linked" do
          existing_registration.event_registration_organizations.destroy_all
          submit_form(org_name: "Riverside Healing Arts Collective")

          get link_organization_event_registration_path(existing_registration)

          expect(response.body).to include("Riverside Healing Arts Collective")
          expect(response.body).to include(">Pending<")
        end

        it "does not show the 'Pending' badge once an organization is linked" do
          submit_form(org_name: "Riverside Healing Arts Collective")

          get link_organization_event_registration_path(existing_registration)

          expect(response.body).not_to include(">Pending<")
        end

        it "shows 'Create org & link' when the submitted org has no existing match" do
          submit_form(org_name: "Brand New Unlisted Org")

          get link_organization_event_registration_path(existing_registration)

          expect(response.body).to include(create_organization_event_registration_path(existing_registration))
        end

        it "hides 'Create org & link' when an org with the submitted name already exists" do
          create(:organization, name: "Already Exists Org")
          submit_form(org_name: "Already Exists Org")

          get link_organization_event_registration_path(existing_registration)

          expect(response.body).not_to include(create_organization_event_registration_path(existing_registration))
        end

        context "section collapse state" do
          it "expands the form submission section when nothing was submitted" do
            get link_organization_event_registration_path(existing_registration)

            expect(details_open?(response.body, "Registration form submission")).to be true
          end

          it "expands the form submission section when the submitted org has no match" do
            submit_form(org_name: "Nonexistent Agency XYZ")

            get link_organization_event_registration_path(existing_registration)

            expect(details_open?(response.body, "Registration form submission")).to be true
          end

          it "keeps the form submission section expanded even when the submitted org already exists" do
            submit_form(org_name: organization.name)

            get link_organization_event_registration_path(existing_registration)

            expect(details_open?(response.body, "Registration form submission")).to be true
          end

          it "expands the other-affiliations section when there are none" do
            get link_organization_event_registration_path(existing_registration)

            expect(details_open?(response.body, "other affiliations")).to be true
          end

          it "keeps the other-affiliations section expanded when the person has other affiliations" do
            create(:affiliation, person: regular_user.person, organization: create(:organization, name: "Unlinked Co"), title: "Member")

            get link_organization_event_registration_path(existing_registration)

            expect(details_open?(response.body, "other affiliations")).to be true
          end
        end
      end

      describe "POST /event_registrations/:id/select_organization" do
        # The facilitator affiliation these link-flow examples assert is only minted
        # off a facilitator-training event.
        let(:event) { create(:event, title: "Test Event", facilitator_training: true) }

        it "redirects with an alert when submitted without choosing an organization" do
          post select_organization_event_registration_path(existing_registration), params: { organization_id: "" }

          expect(response).to redirect_to(link_organization_event_registration_path(existing_registration))
          expect(flash[:alert]).to be_present
        end

        it "links the org to the registration and the person, then returns to the edit page" do
          existing_registration.update!(status: "attended")
          expect {
            post select_organization_event_registration_path(existing_registration),
              params: { organization_id: organization.id }
          }.to change { existing_registration.organizations.count }.by(1)
            .and change { regular_user.person.organizations.count }.by(1)

          expect(response).to redirect_to(link_organization_event_registration_path(existing_registration))
        end

        it "attributes the org fill to the submission that named it, so its changes audit updates" do
          reg_form = create(:form, name: "Reg form")
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          { "organization_name" => organization.name, "organization_website" => "helpinghands.org" }.each do |identifier, value|
            field = create(:form_field, form: reg_form, field_identifier: identifier)
            create(:form_answer, form_submission: submission, form_field: field, submitted_answer: value)
          end

          tracked = []
          allow_any_instance_of(Ahoy::Tracker).to receive(:track) do |_instance, name, props|
            tracked << [ name, props ]
          end

          post select_organization_event_registration_path(existing_registration),
            params: { organization_id: organization.id }

          org_events = tracked.select { |name, _| name == "update.organization" }
          expect(org_events).not_to be_empty
          org_events.each { |_name, props| expect(props[:form_submission_id]).to eq(submission.id) }
        end

        it "creates a job affiliation and a facilitator affiliation from the submitted position" do
          reg_form = create(:form, name: "Reg form")
          field = create(:form_field, form: reg_form, field_identifier: FormField::ORGANIZATION_POSITION_FIELD_IDENTIFIER)
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          create(:form_answer, form_submission: submission, form_field: field, submitted_answer: "Counselor")
          existing_registration.update!(status: "attended")

          post select_organization_event_registration_path(existing_registration),
            params: { organization_id: organization.id }

          expect(regular_user.person.affiliations.where(organization: organization).map(&:display_title))
            .to contain_exactly("Counselor", "Facilitator")
        end

        it "leaves the facilitator affiliation for marking attended when they aren't yet" do
          reg_form = create(:form, name: "Reg form")
          field = create(:form_field, form: reg_form, field_identifier: FormField::ORGANIZATION_POSITION_FIELD_IDENTIFIER)
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          create(:form_answer, form_submission: submission, form_field: field, submitted_answer: "Counselor")
          existing_registration.update!(status: "registered")

          post select_organization_event_registration_path(existing_registration),
            params: { organization_id: organization.id }
          expect(regular_user.person.affiliations.where(organization: organization).pluck(:title)).to contain_exactly("Counselor")

          existing_registration.reload.update!(status: "attended")
          expect(regular_user.person.affiliations.where(organization: organization).map(&:display_title))
            .to contain_exactly("Counselor", "Facilitator")
        end

        it "creates a facilitator affiliation even when no position was submitted" do
          existing_registration.update!(status: "attended")
          post select_organization_event_registration_path(existing_registration),
            params: { organization_id: organization.id }

          expect(regular_user.person.affiliations.where(organization: organization).map(&:display_title))
            .to contain_exactly("Facilitator")
        end

        it "back-applies the org link onto the submission that describes it" do
          reg_form = create(:form, name: "Reg form")
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)

          post select_organization_event_registration_path(existing_registration),
            params: { organization_id: organization.id }

          expect(submission.reload.linked_organization_ids).to eq([ organization.id ])
        end

        it "back-applies the link to every submission that names the org, pinning one" do
          reg_form = create(:form, name: "Reg form")
          field = create(:form_field, form: reg_form, field_identifier: "organization_name")
          create(:event_form, :registration, event: event, form: reg_form)
          sub1 = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          sub2 = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          [ sub1, sub2 ].each do |submission|
            create(:form_answer, form_submission: submission, form_field: field, submitted_answer: "Helping Hands")
          end

          post select_organization_event_registration_path(existing_registration),
            params: { organization_id: organization.id }

          expect(sub1.reload.linked_organization_ids).to include(organization.id)
          expect(sub2.reload.linked_organization_ids).to include(organization.id)
          # The link row still pins a single submission — only the metadata link fans out.
          link = existing_registration.event_registration_organizations.find_by(organization: organization)
          expect([ sub1.id, sub2.id ]).to include(link.form_submission_id)
        end

        it "leaves a submission that named a different org unlinked" do
          reg_form = create(:form, name: "Reg form")
          field = create(:form_field, form: reg_form, field_identifier: "organization_name")
          create(:event_form, :registration, event: event, form: reg_form)
          matching = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          other = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          create(:form_answer, form_submission: matching, form_field: field, submitted_answer: "Helping Hands")
          create(:form_answer, form_submission: other, form_field: field, submitted_answer: "Beta Agency")

          post select_organization_event_registration_path(existing_registration),
            params: { organization_id: organization.id }

          expect(matching.reload.linked_organization_ids).to include(organization.id)
          expect(other.reload.linked_organization_ids).to be_empty
        end

        it "leaves another event's submission on the shared registration form unlinked" do
          reg_form = create(:form, name: "Reg form")
          field = create(:form_field, form: reg_form, field_identifier: "organization_name")
          other_event = create(:event, title: "Other Event")
          [ event, other_event ].each { |e| create(:event_form, :registration, event: e, form: reg_form) }
          this_submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          other_submission = create(:form_submission, person: regular_user.person, form: reg_form, event: other_event)
          [ this_submission, other_submission ].each do |submission|
            create(:form_answer, form_submission: submission, form_field: field, submitted_answer: "Helping Hands")
          end

          post select_organization_event_registration_path(existing_registration),
            params: { organization_id: organization.id }

          expect(this_submission.reload.linked_organization_ids).to include(organization.id)
          expect(other_submission.reload.linked_organization_ids).to be_empty
        end

        it "records the linking registration on the created affiliations" do
          post select_organization_event_registration_path(existing_registration),
            params: { organization_id: organization.id }

          expect(regular_user.person.affiliations.where(organization: organization).map(&:event_registration))
            .to all(eq(existing_registration))
        end

        it "creates only the job affiliation for a non-facilitator-training event" do
          existing_registration.event.update!(facilitator_training: false)
          reg_form = create(:form, name: "Reg form")
          field = create(:form_field, form: reg_form, field_identifier: FormField::ORGANIZATION_POSITION_FIELD_IDENTIFIER)
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          create(:form_answer, form_submission: submission, form_field: field, submitted_answer: "Counselor")

          post select_organization_event_registration_path(existing_registration),
            params: { organization_id: organization.id }

          expect(regular_user.person.affiliations.where(organization: organization).map(&:display_title))
            .to contain_exactly("Counselor")
        end

        it "builds the org address from the submission and links the affiliations to it" do
          reg_form = create(:form, name: "Reg form")
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          { "organization_street" => "1 Main St", "organization_city" => "Austin", "organization_state" => "TX", "organization_zip" => "78701", "organization_country" => "USA" }.each do |identifier, value|
            field = create(:form_field, form: reg_form, field_identifier: identifier)
            create(:form_answer, form_submission: submission, form_field: field, submitted_answer: value)
          end

          post select_organization_event_registration_path(existing_registration),
            params: { organization_id: organization.id }

          address = organization.addresses.find_by(city: "Austin")
          expect(address).to be_present
          expect(address.country).to eq("USA")
          expect(regular_user.person.affiliations.where(organization: organization).map(&:organization_address))
            .to all(eq(address))
        end

        it "links the affiliation to the org's sole address when the submission carried none" do
          address = create(:address, addressable: organization, city: "Austin", state: "TX")

          post select_organization_event_registration_path(existing_registration), params: { organization_id: organization.id }

          expect(regular_user.person.affiliations.where(organization: organization).map(&:organization_address))
            .to all(eq(address))
        end

        it "fills the org's blank type and website from the submission and says so" do
          organization.update!(organization_type: nil, website_url: nil)
          reg_form = create(:form, name: "Reg form")
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          { "organization_website" => "helpinghands.org", "organization_type" => "501c3/nonprofit" }.each do |identifier, value|
            field = create(:form_field, form: reg_form, field_identifier: identifier)
            create(:form_answer, form_submission: submission, form_field: field, submitted_answer: value)
          end

          post select_organization_event_registration_path(existing_registration), params: { organization_id: organization.id }

          expect(organization.reload.website_url).to include("helpinghands.org")
          expect(organization.organization_type).to eq("501c3/nonprofit")
          expect(flash[:notice]).to include("Saved from the form").and include("Type").and include("Website")
        end

        # The flash is gone by the next page load, so what the form changed on an
        # org that already existed is recorded on the link itself.
        it "records what the form filled on the link, and shows it on the page afterwards" do
          organization.update!(organization_type: nil, website_url: nil)
          reg_form = create(:form, name: "Reg form")
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          { "organization_website" => "helpinghands.org", "organization_city" => "Austin", "organization_state" => "TX" }.each do |identifier, value|
            field = create(:form_field, form: reg_form, field_identifier: identifier)
            create(:form_answer, form_submission: submission, form_field: field, submitted_answer: value)
          end

          post select_organization_event_registration_path(existing_registration), params: { organization_id: organization.id }

          link = existing_registration.event_registration_organizations.find_by(organization: organization)
          expect(link.form_autofill_changes.map(&:description)).to contain_exactly("Website", "Work address in Austin")
          # The value that landed in each field is recorded, not just its name.
          expect(link.form_autofill_changes.map(&:value)).to include("helpinghands.org")

          get link_organization_event_registration_path(existing_registration)

          expect(response.body).to include("Filled from this registration's form")
            .and include("Work address in Austin")
            .and include("helpinghands.org")
        end

        it "does not seed or report another org's answers when linking an extra organization" do
          create(:event_registration_organization, event_registration: existing_registration, organization: organization)
          other = create(:organization, name: "Zebra Center", website_url: nil, organization_type: nil)
          reg_form = create(:form, name: "Reg form")
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          { "organization_name" => "Helping Hands", "organization_website" => "helpinghands.org" }.each do |identifier, value|
            field = create(:form_field, form: reg_form, field_identifier: identifier)
            create(:form_answer, form_submission: submission, form_field: field, submitted_answer: value)
          end

          post select_organization_event_registration_path(existing_registration), params: { organization_id: other.id }

          expect(other.reload.website_url).to be_nil
          expect(flash[:warning]).to be_nil
        end

        # The registrant typed that title about the org they named, not about an
        # unrelated one an admin linked by hand.
        it "does not apply the submitted position to an extra organization the submission doesn't name" do
          create(:event_registration_organization, event_registration: existing_registration, organization: organization)
          other = create(:organization, name: "Zebra Center")
          reg_form = create(:form, name: "Reg form")
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          { "organization_name" => "Helping Hands", "organization_position" => "Counselor" }.each do |identifier, value|
            field = create(:form_field, form: reg_form, field_identifier: identifier)
            create(:form_answer, form_submission: submission, form_field: field, submitted_answer: value)
          end

          existing_registration.update!(status: "attended")
          post select_organization_event_registration_path(existing_registration), params: { organization_id: other.id }

          expect(regular_user.person.affiliations.where(organization: other).map(&:display_title)).to contain_exactly("Facilitator")
        end

        it "replaces the saved type/website and warns the admin to reapply newer edits" do
          organization.update!(organization_type: "For-profit", website_url: "https://curated.org")
          reg_form = create(:form, name: "Reg form")
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          { "organization_website" => "https://other.org", "organization_type" => "Government agency" }.each do |identifier, value|
            field = create(:form_field, form: reg_form, field_identifier: identifier)
            create(:form_answer, form_submission: submission, form_field: field, submitted_answer: value)
          end

          post select_organization_event_registration_path(existing_registration), params: { organization_id: organization.id }

          expect(organization.reload.organization_type).to eq("Government agency")
          expect(organization.website_url).to eq("https://other.org")
          expect(flash[:warning]).to include("replaced saved values").and include("was “For-profit”").and include("reapply")
        end

        # The pin follows the submission that describes the org, not the subset of
        # answers that changed the record.
        it "pins the submission even when nothing was written" do
          organization.update!(organization_type: "For-profit", website_url: "https://curated.org")
          reg_form = create(:form, name: "Reg form")
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          { "organization_website" => "https://curated.org", "organization_type" => "For-profit" }.each do |identifier, value|
            field = create(:form_field, form: reg_form, field_identifier: identifier)
            create(:form_answer, form_submission: submission, form_field: field, submitted_answer: value)
          end

          post select_organization_event_registration_path(existing_registration), params: { organization_id: organization.id }

          link = existing_registration.event_registration_organizations.find_by(organization: organization)
          expect(link).to have_attributes(form_submission: submission, form_autofill_changes: [])
        end

        # The submission that describes an org is pinned on the link when it's made,
        # so the discrepancy note survives however many orgs are linked afterwards.
        # Recomputing the pairing per request would drop it here: the org's name isn't
        # what the registrant typed, so the sole-submission/sole-org fallback is what
        # paired them, and that fallback stops applying at the second linked org.
        it "keeps the discrepancy note on an org linked under a name the registrant didn't type" do
          organization.update!(name: "Acme Corporation", organization_type: "For-profit")
          reg_form = create(:form, name: "Reg form")
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          { "organization_name" => "Acme Inc", "organization_type" => "Government agency" }.each do |identifier, value|
            field = create(:form_field, form: reg_form, field_identifier: identifier)
            create(:form_answer, form_submission: submission, form_field: field, submitted_answer: value)
          end

          post select_organization_event_registration_path(existing_registration), params: { organization_id: organization.id }
          post select_organization_event_registration_path(existing_registration),
            params: { organization_id: create(:organization, name: "Zebra Center").id }
          get link_organization_event_registration_path(existing_registration)

          cards = Nokogiri::HTML(response.body).css("li").select { |li| li.text.include?("Unlink") }
          expect(cards.find { |li| li.text.include?("Acme Corporation") }.text).to include("Government agency")
        end

        it "escapes a submitted answer before putting it in the flash warning" do
          organization.update!(website_url: "https://curated.org")
          reg_form = create(:form, name: "Reg form")
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          field = create(:form_field, form: reg_form, field_identifier: "organization_website")
          create(:form_answer, form_submission: submission, form_field: field, submitted_answer: "<img src=x onerror=alert(1)>")

          post select_organization_event_registration_path(existing_registration), params: { organization_id: organization.id }
          follow_redirect!

          # Flash messages are rendered with html_safe, so the raw tag must never survive.
          expect(response.body).not_to include("<img src=x onerror=alert(1)>")
          expect(flash.now[:warning].to_s).to include("&lt;img src=x")
        end

        it "links without a 500 when the submitted address has no ZIP" do
          reg_form = create(:form, name: "Reg form")
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          { "organization_city" => "Austin", "organization_state" => "TX" }.each do |identifier, value|
            field = create(:form_field, form: reg_form, field_identifier: identifier)
            create(:form_answer, form_submission: submission, form_field: field, submitted_answer: value)
          end

          post select_organization_event_registration_path(existing_registration), params: { organization_id: organization.id }

          expect(response).to redirect_to(link_organization_event_registration_path(existing_registration))
          expect(organization.addresses.find_by(city: "Austin")).to have_attributes(street_address: "", zip_code: "")
        end

        it "names the city of the work address it created" do
          reg_form = create(:form, name: "Reg form")
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          { "organization_street" => "1 Main St", "organization_city" => "Austin", "organization_state" => "TX", "organization_zip" => "78701" }.each do |identifier, value|
            field = create(:form_field, form: reg_form, field_identifier: identifier)
            create(:form_answer, form_submission: submission, form_field: field, submitted_answer: value)
          end

          post select_organization_event_registration_path(existing_registration), params: { organization_id: organization.id }

          expect(flash[:notice]).to include("Saved from the form: Work address in Austin")
        end

        it "does not claim the work address was saved when the submission changed nothing on it" do
          create(:address, addressable: organization, street_address: "5 Oak Ave", city: "Austin", state: "TX", zip_code: "78701", country: "USA")
          reg_form = create(:form, name: "Reg form")
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          { "organization_street" => "5 Oak Ave", "organization_city" => "Austin", "organization_state" => "TX", "organization_zip" => "78701" }.each do |identifier, value|
            field = create(:form_field, form: reg_form, field_identifier: identifier)
            create(:form_answer, form_submission: submission, form_field: field, submitted_answer: value)
          end

          post select_organization_event_registration_path(existing_registration), params: { organization_id: organization.id }

          expect(flash[:notice]).not_to include("work address")
          expect(flash[:warning]).to be_nil
        end

        it "reports only the address fields it actually filled" do
          create(:address, addressable: organization, street_address: "1 Main St", city: "Austin", state: "TX", zip_code: "", country: "USA")
          reg_form = create(:form, name: "Reg form")
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          { "organization_street" => "1 Main St", "organization_city" => "Austin", "organization_state" => "TX", "organization_zip" => "78701" }.each do |identifier, value|
            field = create(:form_field, form: reg_form, field_identifier: identifier)
            create(:form_answer, form_submission: submission, form_field: field, submitted_answer: value)
          end

          post select_organization_event_registration_path(existing_registration), params: { organization_id: organization.id }

          expect(flash[:notice]).to include("Saved from the form: ZIP on the Austin work address")
        end
      end

      describe "POST /event_registrations/:id/create_organization" do
        # The facilitator affiliation these link-flow examples assert is only minted
        # off a facilitator-training event.
        let(:event) { create(:event, title: "Test Event", facilitator_training: true) }

        it "creates an org from the submitted name and links it" do
          create(:organization_status, name: "Active")
          reg_form = create(:form, name: "Reg form")
          field = create(:form_field, form: reg_form, field_identifier: "organization_name")
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          create(:form_answer, form_submission: submission, form_field: field, submitted_answer: "Brand New Org")

          expect {
            post create_organization_event_registration_path(existing_registration)
          }.to change(Organization, :count).by(1)

          expect(existing_registration.organizations.pluck(:name)).to include("Brand New Org")
          expect(response).to redirect_to(link_organization_event_registration_path(existing_registration))
        end

        it "creates a job affiliation and a facilitator affiliation for the new org from the submitted position" do
          create(:organization_status, name: "Active")
          reg_form = create(:form, name: "Reg form")
          name_field = create(:form_field, form: reg_form, field_identifier: FormField::ORGANIZATION_NAME_FIELD_IDENTIFIER)
          position_field = create(:form_field, form: reg_form, field_identifier: FormField::ORGANIZATION_POSITION_FIELD_IDENTIFIER)
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          create(:form_answer, form_submission: submission, form_field: name_field, submitted_answer: "Brand New Org")
          create(:form_answer, form_submission: submission, form_field: position_field, submitted_answer: "Counselor")
          existing_registration.update!(status: "attended")

          post create_organization_event_registration_path(existing_registration)

          organization = Organization.find_by(name: "Brand New Org")
          expect(regular_user.person.affiliations.where(organization: organization).map(&:display_title))
            .to contain_exactly("Counselor", "Facilitator")
        end

        it "builds the new org's address from the submission and links the affiliations to it" do
          create(:organization_status, name: "Active")
          reg_form = create(:form, name: "Reg form")
          name_field = create(:form_field, form: reg_form, field_identifier: FormField::ORGANIZATION_NAME_FIELD_IDENTIFIER)
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          create(:form_answer, form_submission: submission, form_field: name_field, submitted_answer: "Brand New Org")
          { "organization_street" => "1 Main St", "organization_city" => "Austin", "organization_state" => "TX", "organization_zip" => "78701" }.each do |identifier, value|
            field = create(:form_field, form: reg_form, field_identifier: identifier)
            create(:form_answer, form_submission: submission, form_field: field, submitted_answer: value)
          end

          post create_organization_event_registration_path(existing_registration)

          organization = Organization.find_by(name: "Brand New Org")
          address = organization.addresses.find_by(city: "Austin")
          expect(address).to be_present
          expect(regular_user.person.affiliations.where(organization: organization).map(&:organization_address))
            .to all(eq(address))
        end

        it "populates the new org's website and type from the submission" do
          create(:organization_status, name: "Active")
          reg_form = create(:form, name: "Reg form")
          name_field = create(:form_field, form: reg_form, field_identifier: "organization_name")
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          create(:form_answer, form_submission: submission, form_field: name_field, submitted_answer: "Brand New Org")
          { "organization_website" => "helpinghands.org", "organization_type" => "501c3/nonprofit" }.each do |identifier, value|
            field = create(:form_field, form: reg_form, field_identifier: identifier)
            create(:form_answer, form_submission: submission, form_field: field, submitted_answer: value)
          end

          post create_organization_event_registration_path(existing_registration)

          organization = Organization.find_by(name: "Brand New Org")
          expect(organization.website_url).to include("helpinghands.org")
          expect(organization.organization_type).to eq("501c3/nonprofit")
        end

        it "links an existing org instead of creating a duplicate" do
          existing = create(:organization, name: "Existing Org")
          reg_form = create(:form, name: "Reg form")
          field = create(:form_field, form: reg_form, field_identifier: "organization_name")
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          create(:form_answer, form_submission: submission, form_field: field, submitted_answer: "Existing Org")

          expect {
            post create_organization_event_registration_path(existing_registration)
          }.not_to change(Organization, :count)

          expect(existing_registration.organizations).to include(existing)
        end

        it "fills a blank website and type on an existing org from the submission" do
          existing = create(:organization, name: "Existing Org", website_url: nil, organization_type: nil)
          reg_form = create(:form, name: "Reg form")
          name_field = create(:form_field, form: reg_form, field_identifier: "organization_name")
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          create(:form_answer, form_submission: submission, form_field: name_field, submitted_answer: "Existing Org")
          { "organization_website" => "helpinghands.org", "organization_type" => "Government agency" }.each do |identifier, value|
            field = create(:form_field, form: reg_form, field_identifier: identifier)
            create(:form_answer, form_submission: submission, form_field: field, submitted_answer: value)
          end

          post create_organization_event_registration_path(existing_registration)

          expect(existing.reload.website_url).to include("helpinghands.org")
          expect(existing.organization_type).to eq("Government agency")
          expect(existing_registration.event_registration_organizations.find_by(organization: existing).form_autofill_changes.map(&:description))
            .to contain_exactly("Website", "Type")
        end

        # Everything on an org we just created came from the form, so there is
        # nothing to flag as changed on it.
        it "records no form fills on an org it created from the submission" do
          create(:organization_status, name: "Active")
          reg_form = create(:form, name: "Reg form")
          name_field = create(:form_field, form: reg_form, field_identifier: "organization_name")
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          create(:form_answer, form_submission: submission, form_field: name_field, submitted_answer: "Brand New Org")
          field = create(:form_field, form: reg_form, field_identifier: "organization_website")
          create(:form_answer, form_submission: submission, form_field: field, submitted_answer: "brandnew.org")

          post create_organization_event_registration_path(existing_registration)

          organization = Organization.find_by(name: "Brand New Org")
          expect(organization.website_url).to include("brandnew.org")
          expect(existing_registration.event_registration_organizations.find_by(organization: organization).form_autofill_changes).to be_empty
        end

        # An org built out of the submission is still an org the submission wrote,
        # so it's pinned like any other. Only the "filled from the form" note is
        # skipped for a new org — there's no prior value it could have changed.
        it "pins the submission on an org it created from it" do
          create(:organization_status, name: "Active")
          reg_form = create(:form, name: "Reg form")
          name_field = create(:form_field, form: reg_form, field_identifier: "organization_name")
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          create(:form_answer, form_submission: submission, form_field: name_field, submitted_answer: "Brand New Org")

          post create_organization_event_registration_path(existing_registration)

          organization = Organization.find_by(name: "Brand New Org")
          link = existing_registration.event_registration_organizations.find_by(organization: organization)
          expect(link.form_submission).to eq(submission)
        end

        it "overwrites an existing org's website and type with the submission's answers" do
          existing = create(:organization, name: "Existing Org", website_url: "https://curated.org", organization_type: "For-profit")
          reg_form = create(:form, name: "Reg form")
          name_field = create(:form_field, form: reg_form, field_identifier: "organization_name")
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          create(:form_answer, form_submission: submission, form_field: name_field, submitted_answer: "Existing Org")
          { "organization_website" => "helpinghands.org", "organization_type" => "Government agency" }.each do |identifier, value|
            field = create(:form_field, form: reg_form, field_identifier: identifier)
            create(:form_answer, form_submission: submission, form_field: field, submitted_answer: value)
          end

          post create_organization_event_registration_path(existing_registration)

          expect(existing.reload.website_url).to eq("helpinghands.org")
          expect(existing.organization_type).to eq("Government agency")
        end

        it "does nothing when no organization name was submitted" do
          expect {
            post create_organization_event_registration_path(existing_registration)
          }.not_to change(Organization, :count)

          expect(existing_registration.organizations).to be_empty
          expect(response).to redirect_to(link_organization_event_registration_path(existing_registration))
          expect(flash[:alert]).to be_present
        end

        it "creates the specific submitted org named in the request" do
          create(:organization_status, name: "Active")
          reg_form = create(:form, name: "Reg form")
          field = create(:form_field, form: reg_form, field_identifier: "organization_name")
          create(:event_form, :registration, event: event, form: reg_form)
          sub1 = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          create(:form_answer, form_submission: sub1, form_field: field, submitted_answer: "Alpha Agency")
          sub2 = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          create(:form_answer, form_submission: sub2, form_field: field, submitted_answer: "Beta Agency")

          post create_organization_event_registration_path(existing_registration), params: { organization_name: "Beta Agency" }

          expect(existing_registration.organizations.pluck(:name)).to include("Beta Agency")
          expect(existing_registration.organizations.pluck(:name)).not_to include("Alpha Agency")
        end

        it "rejects creating an org name the registrant didn't submit" do
          create(:organization_status, name: "Active")
          reg_form = create(:form, name: "Reg form")
          field = create(:form_field, form: reg_form, field_identifier: "organization_name")
          create(:event_form, :registration, event: event, form: reg_form)
          submission = create(:form_submission, person: regular_user.person, form: reg_form, event: event)
          create(:form_answer, form_submission: submission, form_field: field, submitted_answer: "Alpha Agency")

          expect {
            post create_organization_event_registration_path(existing_registration), params: { organization_name: "Made Up Org" }
          }.not_to change(Organization, :count)

          expect(flash[:alert]).to be_present
        end
      end

      describe "DELETE /event_registrations/:id/unlink_organization" do
        before do
          create(:event_registration_organization, event_registration: existing_registration, organization: organization)
          create(:affiliation, person: regular_user.person, organization: organization)
        end

        it "removes only the registration link, leaving the person's affiliation intact" do
          expect {
            delete unlink_organization_event_registration_path(existing_registration),
              params: { organization_id: organization.id }
          }.to change { existing_registration.organizations.count }.by(-1)

          expect(regular_user.person.affiliations.where(organization: organization)).to exist
          expect(response).to redirect_to(link_organization_event_registration_path(existing_registration))
        end
      end
    end
  end

  # ============================================================
  # REGULAR USER
  # ============================================================
  context "as a regular user" do
    let(:event) { create(:event) }

    before do
      sign_in regular_user
    end

    describe "GET /event_registrations" do
      it "redirects to root" do
        get event_registrations_path
        expect(response).to redirect_to(root_path)
      end
    end

    describe "GET /event_registrations/:id (admin-only show)" do
      it "redirects to root (unauthorized)" do
        get event_registration_path(existing_registration)
        expect(response).to redirect_to(root_path)
      end
    end

    describe "PATCH /event_registrations/:id/toggle_certificate_issued" do
      it "is forbidden for the registrant themselves" do
        patch toggle_certificate_issued_event_registration_path(existing_registration), params: { value: "1" }
        expect(response).to redirect_to(root_path)
        expect(existing_registration.reload).not_to be_certificate_sent
      end
    end

    describe "POST /event_registrations" do
      context "when no registration exists yet" do
        it "creates a new EventRegistration" do
          expect {
            post event_registrations_path,
                 params: {
                   event_registration: {
                     event_id: new_event.id,
                     registrant_id: regular_user.person.id
                   }
                 }
          }.to change(EventRegistration, :count).by(1)
        end
      end

      context "when a registration already exists" do
        it "does not create a duplicate registration" do
          expect {
            post event_registrations_path,
                 params: {
                   event_registration: {
                     event_id: event.id,
                     registrant_id: regular_user.person.id
                   }
                 }
          }.not_to change(EventRegistration, :count)

          expect(response).to redirect_to(event_registrations_path)
          expect(flash[:alert]).to be_present
        end
      end

      context "with invalid parameters" do
        it "does not create a registration" do
          expect {
            post event_registrations_path,
                 params: { event_registration: { event_id: nil } }
          }.not_to change(EventRegistration, :count)
        end
      end
    end

    describe "GET /event_registrations/:id/confirm" do
      it "redirects to root (unauthorized)" do
        get confirm_event_registration_path(existing_registration)
        expect(response).to redirect_to(root_path)
      end
    end

    describe "GET /event_registrations/:id/transfer" do
      it "redirects to root (admin only)" do
        get transfer_event_registration_path(existing_registration)
        expect(response).to redirect_to(root_path)
      end
    end

    describe "PATCH /event_registrations/:id/update_status_before_transfer" do
      it "redirects to root (admin only)" do
        existing_registration.update_columns(status: "transferred_out")
        patch update_status_before_transfer_event_registration_path(existing_registration), params: { status_before_transfer: "no_show" }
        expect(response).to redirect_to(root_path)
        expect(existing_registration.reload.status_before_transfer).to be_nil
      end
    end

    describe "POST /event_registrations/:id/process_confirm" do
      it "redirects to root (unauthorized)" do
        post process_confirm_event_registration_path(existing_registration)
        expect(response).to redirect_to(root_path)
      end
    end

    describe "PATCH /event_registrations/:id" do
      it "can update attendance status" do
        patch event_registration_path(existing_registration),
              params: { event_registration: { status: "cancelled" } }

        expect(existing_registration.reload.status).to eq("cancelled")
        expect(response).to redirect_to(registration_ticket_path(existing_registration.slug))
        expect(flash[:notice]).to eq("Registration was successfully updated.")
      end

      it "cannot update event_id" do
        original_event_id = existing_registration.event_id

        patch event_registration_path(existing_registration),
              params: { event_registration: { event_id: new_event.id } }

        expect(existing_registration.reload.event_id).to eq(original_event_id)
      end
    end

    describe "DELETE /event_registrations/:id" do
      context "when the record exists" do
        it "deletes the registration" do
          expect {
            delete event_registration_path(existing_registration)
          }.to change(EventRegistration, :count).by(-1)

          expect(response).to redirect_to(event_registrations_path)
          expect(flash[:notice]).to eq("Registration deleted.")
        end
      end

      context "when destroy fails" do
        it "sets alert flash" do
          allow_any_instance_of(EventRegistration).to receive(:destroy).and_return(false)
          allow_any_instance_of(EventRegistration).to receive_message_chain(:errors, :full_messages)
                                                        .and_return([ "Could not delete" ])

          delete event_registration_path(existing_registration)

          expect(response).to redirect_to(event_registrations_path)
          expect(flash[:alert]).to eq("Could not delete")
        end
      end
    end
  end

  # ============================================================
  # GUEST
  # ============================================================
  context "as a guest" do
    describe "GET /event_registrations" do
      it "redirects to new user session path" do
        get event_registrations_path
        expect(response).to redirect_to(new_user_session_path)
      end
    end

    describe "POST /event_registrations" do
      it "does not create a registration" do
        expect {
          post event_registrations_path,
               params: { event_registration: { event_id: event.id, registrant_id: regular_user.person.id } }
        }.not_to change(EventRegistration, :count)

        expect(response).to redirect_to(new_user_session_path)
      end
    end

    describe "PATCH /event_registrations/:id" do
      it "redirects to new user session path" do
        patch event_registration_path(existing_registration),
              params: { event_registration: { event_id: new_event.id } }

        expect(response).to redirect_to(new_user_session_path)
      end
    end

    describe "DELETE /event_registrations/:id" do
      it "does not delete the registration" do
        expect {
          delete event_registration_path(existing_registration)
        }.not_to change(EventRegistration, :count)

        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end
end
