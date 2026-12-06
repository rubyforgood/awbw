require "rails_helper"

RSpec.describe "Scholarships", type: :request do
  let(:admin)        { create(:user, :with_person, super_user: true) }
  let(:event)        { create(:event, cost_cents: 10000) }
  let(:registration) { create(:event_registration, event: event) }
  let(:scholarship)  { create(:scholarship, recipient: registration.registrant, amount_cents: 5000, tasks_completed: true) }
  let!(:allocation)  { create(:allocation, source: scholarship, allocatable: registration, amount: 5000) }

  before { sign_in admin }

  describe "GET /scholarships/:id/edit" do
    it_behaves_like "a page with a change log" do
      let(:record) { scholarship }
      let(:page_path) { edit_scholarship_path(scholarship) }
    end

    it "renders the cost summary with event cost, scholarship amount, and still owed" do
      get edit_scholarship_path(scholarship)

      expect(response).to have_http_status(:success)
      expect(response.body).to include("Event cost")
      expect(response.body).to include("Scholarship amount")
      expect(response.body).to include("Still owed")
    end

    it "flags a completed scholarship as allocated and wires the live-preview controller" do
      get edit_scholarship_path(scholarship)

      expect(response.body).to include("scholarship-preview")
      # A non-zero award tints the amount box fuchsia to signal the allocation.
      expect(response.body).to match(/data-scholarship-preview-target="amountBox"[^>]*border-fuchsia-300 bg-fuchsia-50/)
      # Event cost $100 with $50 allocated leaves $50 owed.
      expect(response.body).to include("$50")
    end

    it "renders the scholarship amount field with a non-negative minimum" do
      get edit_scholarship_path(scholarship)

      expect(response.body).to match(/<input(?=[^>]*name="scholarship\[amount_dollars\]")(?=[^>]*min="0")[^>]*>/)
    end

    it "shows the registrant's scholarship form answers with a link to the full submission" do
      form = create(:form, name: "Registration Form")
      create(:event_form, event: event, form: form, role: "registration")
      field = create(:form_field, form: form, section: "scholarship",
                     name: "Why do you need a scholarship?", answer_type: :free_form_input_paragraph)
      submission = create(:form_submission, person: registration.registrant, form: form)
      create(:form_answer, form_submission: submission, form_field: field, submitted_answer: "Limited budget")

      get edit_scholarship_path(scholarship)

      expect(response.body).to include("Form submission")
      expect(response.body).to include("Why do you need a scholarship?")
      expect(response.body).to include("Limited budget")
      expect(response.body).to include("View full submission")
      expect(response.body).to include(event_public_registration_path(event, reg: registration.slug))
    end

    it "shows answers submitted on the event's dedicated scholarship form" do
      scholarship_form = create(:form, name: "Scholarship Application")
      create(:event_form, event: event, form: scholarship_form, role: "scholarship")
      field = create(:form_field, form: scholarship_form, section: "scholarship",
                     name: "How much can you contribute?", answer_type: :free_form_input_one_line)
      submission = create(:form_submission, person: registration.registrant, form: scholarship_form, role: "scholarship")
      create(:form_answer, form_submission: submission, form_field: field, submitted_answer: "$250")

      get edit_scholarship_path(scholarship)

      expect(response.body).to include("Form submission")
      expect(response.body).to include("How much can you contribute?")
      expect(response.body).to include("$250")
    end

    it "renders the shared event header: event link, training date, and a profile-linked recipient" do
      get edit_scholarship_path(scholarship)

      # Event title links to the event, with the training date alongside.
      expect(response.body).to include(event.title)
      expect(response.body).to include(event_path(event))
      # The header renders event times in the viewer's zone (Pacific by default),
      # so assert the date in that same zone rather than the test's UTC default.
      display_zone = "Pacific Time (US & Canada)"
      expect(response.body).to include(event.start_date.in_time_zone(display_zone).strftime("%b %-d"))

      # Recipient name links to their edit page (header edit-card button).
      expect(response.body).to include(edit_person_path(registration.registrant))
      expect(response.body).to include(registration.registrant.full_name)
    end

    it "lists only grants with funds remaining in the picker, with their remaining-of-total funds" do
      funded = create(:grant, name: "Open Fund", amount_cents: 100_000)
      exhausted = create(:grant, name: "Spent Fund", amount_cents: 20_000)
      create(:scholarship, grant: exhausted, amount_cents: 20_000)

      get edit_scholarship_path(scholarship)

      expect(response.body).to include("Open Fund")
      # Compact remaining/total funds carried on the option for the picker badge.
      expect(response.body).to include("$1k of $1k available")
      expect(response.body).not_to include("Spent Fund")
    end
  end

  describe "GET /scholarships/new" do
    it "shows the registrant's scholarship form answers with a link to the full submission" do
      form = create(:form, name: "Registration Form")
      create(:event_form, event: event, form: form, role: "registration")
      field = create(:form_field, form: form, section: "scholarship",
                     name: "Why do you need a scholarship?", answer_type: :free_form_input_paragraph)
      submission = create(:form_submission, person: registration.registrant, form: form)
      create(:form_answer, form_submission: submission, form_field: field, submitted_answer: "Limited budget")

      get new_scholarship_path(allocatable_sgid: registration.to_sgid.to_s, return_to: "registrants")

      expect(response.body).to include("Form submission")
      expect(response.body).to include("Why do you need a scholarship?")
      expect(response.body).to include("Limited budget")
      expect(response.body).to include("View full submission")
      expect(response.body).to include(event_public_registration_path(event, reg: registration.slug))
    end

    it "shows answers submitted on the event's dedicated scholarship form" do
      scholarship_form = create(:form, name: "Scholarship Application")
      create(:event_form, event: event, form: scholarship_form, role: "scholarship")
      field = create(:form_field, form: scholarship_form, section: "scholarship",
                     name: "How much can you contribute?", answer_type: :free_form_input_one_line)
      submission = create(:form_submission, person: registration.registrant, form: scholarship_form, role: "scholarship")
      create(:form_answer, form_submission: submission, form_field: field, submitted_answer: "$250")

      get new_scholarship_path(allocatable_sgid: registration.to_sgid.to_s, return_to: "registration")

      expect(response.body).to include("Form submission")
      expect(response.body).to include("How much can you contribute?")
      expect(response.body).to include("$250")
    end
  end

  describe "PATCH /scholarships/:id from the registration Edit link" do
    it "returns to the event registration edit page" do
      patch scholarship_path(scholarship, return_to: "registration"),
            params: { scholarship: { amount_dollars: "40" } }

      expect(response).to redirect_to(edit_event_registration_path(registration))
    end
  end

  describe "PATCH /scholarships/:id raising the amount past what's owed" do
    it "re-renders the form with the overshoot warning instead of failing silently" do
      # $100 event: this award holds $50 and another holds $30, leaving $20 owed.
      other = create(:scholarship, recipient: registration.registrant, amount_cents: 3000)
      create(:allocation, source: other, allocatable: registration, amount: 3000)

      patch scholarship_path(scholarship), params: { scholarship: { amount_dollars: "80" } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("Cannot allocate more than remaining event cost. Remaining: $70")
      expect(scholarship.reload.amount_cents).to eq(5000)
    end

    it "caps the amount input at what's owed plus this award" do
      get edit_scholarship_path(scholarship)

      # $50 owed + this award's $50.
      expect(response.body).to match(/<input(?=[^>]*name="scholarship\[amount_dollars\]")(?=[^>]*max="100.0")[^>]*>/)
    end

    it "caps a transferred-out registration's award at the balance shared with its destination" do
      registration.update!(status: "transferred_out")
      destination = create(:event_registration, registrant: registration.registrant, transferred_from_registration: registration)
      create(:allocation, allocatable: destination, amount: 3000,
        source: create(:payment, amount_cents: 3000, amount_cents_remaining: 3000))

      get edit_scholarship_path(scholarship)

      # $20 owed + this award's $50.
      expect(response.body).to match(/<input(?=[^>]*name="scholarship\[amount_dollars\]")(?=[^>]*max="70.0")[^>]*>/)
      expect(response.body).to include("$20")
    end
  end

  describe "PATCH /scholarships/:id from the registrants roster (no return_to)" do
    it "returns to the registrants roster" do
      patch scholarship_path(scholarship),
            params: { scholarship: { amount_dollars: "40" } }

      expect(response).to redirect_to(registrants_event_path(event))
    end
  end

  describe "PATCH /scholarships/:id from the recipients page Edit link" do
    it "returns to the recipients page, scrolled to the participant card" do
      patch scholarship_path(scholarship, return_to: "recipients", participant: registration.slug),
            params: { scholarship: { amount_dollars: "40" } }

      expect(response).to redirect_to(recipients_event_path(event, anchor: "participant-#{registration.slug}"))
    end
  end

  describe "scholarship agreement toggle" do
    it "renders the agreement toggle on the edit form" do
      get edit_scholarship_path(scholarship)

      expect(response.body).to include("Scholarship agreement")
      expect(response.body).to match(/name="scholarship\[agreement_signed\]"/)
    end

    it "persists the agreement_signed flag through update" do
      expect(scholarship.agreement_signed?).to be(false)

      patch scholarship_path(scholarship), params: { scholarship: { agreement_signed: "1" } }

      expect(scholarship.reload.agreement_signed?).to be(true)
    end

    it "shows the agreement status on the show page" do
      scholarship.update!(agreement_signed: true)
      get scholarship_path(scholarship)

      expect(response.body).to include("Agreement accepted")
    end
  end

  describe "re-offering a declined scholarship" do
    before { scholarship.reload.decline_agreement!("Timing no longer works") }

    it "shows the declined banner with a Re-offer button on the edit page" do
      get edit_scholarship_path(scholarship)

      expect(response.body).to include("Declined by recipient")
      expect(response.body).to match(%r{action="#{Regexp.escape(reoffer_scholarship_path(scholarship))}"})
    end

    it "POST reoffer returns the award to pending and re-funds the allocation" do
      expect(allocation.reload.amount).to eq(0)

      post reoffer_scholarship_path(scholarship)

      expect(response).to redirect_to(edit_scholarship_path(scholarship))
      expect(scholarship.reload.agreement_pending?).to be(true)
      expect(allocation.reload.amount).to eq(5_000)
    end
  end

  describe "agreement history attribution" do
    it "names the signed-in admin who recorded an action" do
      patch scholarship_path(scholarship), params: { scholarship: { agreement_signed: true } }
      get edit_scholarship_path(scholarship)

      expect(response.body).to include("by #{admin.full_name}")
    end

    it "does not name an actor who is the scholarship's own recipient" do
      recipient_user = create(:user, super_user: true, person: registration.registrant)
      sign_in recipient_user

      patch scholarship_path(scholarship), params: { scholarship: { agreement_signed: true } }
      get edit_scholarship_path(scholarship)

      expect(response.body).to include("Agreement history")
      expect(response.body).not_to include("by #{recipient_user.full_name}")
    end

    it "shows no actor for a recipient's own self-service response (no signed-in user)" do
      scholarship.decline_agreement!("No longer available")
      get edit_scholarship_path(scholarship)

      expect(response.body).to include("Agreement history")
      expect(response.body).not_to include("by #{admin.full_name}")
    end
  end

  describe "POST /scholarships from the registration Add link" do
    it "returns to the event registration edit page on create (symmetric with View)" do
      expect {
        post scholarships_path(allocatable_sgid: registration.to_sgid.to_s, return_to: "registration"),
             params: { scholarship: { amount_dollars: "40" } }
      }.to change(Scholarship, :count).by(1)

      expect(response).to redirect_to(edit_event_registration_path(registration))
    end

    it "does not create the scholarship and re-renders with a warning when the amount exceeds the remaining owed" do
      # Event costs $100 with $50 already allocated; a $60 award overshoots the $50 remaining.
      expect {
        post scholarships_path(allocatable_sgid: registration.to_sgid.to_s, return_to: "registration"),
             params: { scholarship: { amount_dollars: "60" } }
      }.not_to change(Scholarship, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("Cannot allocate more than remaining event cost")
    end
  end

  describe "adding a scholarship on a transferred-in registration" do
    let(:source) { create(:event_registration, event: event, status: "transferred_out") }
    let(:transferred_in) do
      create(:event_registration, event: create(:event, cost_cents: 5000),
        registrant: source.registrant, transferred_from_registration: source)
    end

    it "opens the new form on the transferred-in registration, priced at the original training" do
      get new_scholarship_path(allocatable_sgid: transferred_in.to_sgid.to_s, return_to: "registration")

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(ApplicationController.helpers.dollars_from_cents(event.cost_cents))
    end

    it "awards more on top of the original registration's scholarship" do
      original = create(:scholarship, recipient: source.registrant, amount_cents: 1_000)
      create(:allocation, source: original, allocatable: source, amount: 1_000)

      expect {
        post scholarships_path(allocatable_sgid: transferred_in.to_sgid.to_s, return_to: "registration"),
             params: { scholarship: { amount_dollars: "10" } }
      }.to change(Scholarship, :count).by(1)

      expect(Scholarship.last.allocation.allocatable).to eq(transferred_in)
      expect(response).to redirect_to(edit_event_registration_path(transferred_in))
    end

    it "still caps the award at what's left across both registrations" do
      create(:allocation, source: create(:scholarship, recipient: source.registrant, amount_cents: event.cost_cents),
                          allocatable: source, amount: event.cost_cents)

      expect {
        post scholarships_path(allocatable_sgid: transferred_in.to_sgid.to_s, return_to: "registration"),
             params: { scholarship: { amount_dollars: "10" } }
      }.not_to change(Scholarship, :count)
    end
  end

  describe "back link follows the page the user came from" do
    it "links the new page back to the registrants roster (anchored to the row) when return_to=registrants" do
      get new_scholarship_path(allocatable_sgid: registration.to_sgid.to_s, return_to: "registrants")

      expect(response.body).to include("href=\"#{registrants_event_path(event, highlight: registration.id, anchor: "registrant-row-#{registration.id}")}\"")
      expect(response.body).not_to include("href=\"#{edit_event_registration_path(registration)}\"")
    end

    it "links the new page back to the registration when return_to=registration" do
      get new_scholarship_path(allocatable_sgid: registration.to_sgid.to_s, return_to: "registration")

      expect(response.body).to include("href=\"#{edit_event_registration_path(registration)}\"")
    end

    it "links the edit page back to the registrants roster (anchored to the row) when return_to=registrants" do
      get edit_scholarship_path(scholarship, return_to: "registrants")

      expect(response.body).to include("href=\"#{registrants_event_path(event, highlight: registration.id, anchor: "registrant-row-#{registration.id}")}\"")
    end

    it "links the edit page back to the registration when return_to=registration" do
      get edit_scholarship_path(scholarship, return_to: "registration")

      expect(response.body).to include("href=\"#{edit_event_registration_path(registration)}\"")
    end

    it "links the edit page back to the recipients page when return_to=recipients" do
      get edit_scholarship_path(scholarship, return_to: "recipients", participant: registration.slug)

      expect(response.body).to include("href=\"#{recipients_event_path(event, anchor: "participant-#{registration.slug}")}\"")
    end
  end

  describe "comments and communications on the edit page" do
    it "renders the combined comments and communications section" do
      get edit_scholarship_path(scholarship)
      expect(response.body).to include("Comments &amp; communications")
      expect(response.body).to include("Add comment")
      expect(response.body).to include("Add communication")
    end

    it "saves a new comment with its topic, authored by the current user" do
      expect {
        patch scholarship_path(scholarship),
              params: { scholarship: { comments_attributes: { "0" => { topic: "Follow-up", body: "Followed up by email" } } } }
      }.to change { scholarship.comments.count }.by(1)

      comment = scholarship.comments.order(:created_at).last
      expect(comment.body).to eq("Followed up by email")
      expect(comment.topic).to eq("Follow-up")
      expect(comment.created_by).to eq(admin)
    end

    it "logs a notification against the scholarship recipient" do
      expect {
        patch scholarship_path(scholarship),
              params: { scholarship: { notifications_attributes: { "0" => { email_subject: "Called recipient" } } } }
      }.to change { scholarship.notifications.count }.by(1)

      note = scholarship.notifications.last
      expect(note.noticeable).to eq(scholarship)
      expect(note.email_subject).to eq("Called recipient")
      expect(note.recipient_email).to eq(scholarship.recipient.preferred_email.presence || "n/a")
    end

    it "edits an existing logged notification in place" do
      note = create(:notification, noticeable: scholarship,
                                   recipient_email: scholarship.recipient.preferred_email.presence || "n/a",
                                   email_subject: "Called recipient", channel: "email", kind: "manual_log",
                                   recipient_role: "person", notification_type: 0)

      patch scholarship_path(scholarship),
            params: { scholarship: { notifications_attributes: { "0" => { id: note.id, email_subject: "Emailed recipient" } } } }

      expect(note.reload.email_subject).to eq("Emailed recipient")
    end
  end

  describe "DELETE /scholarships/:id" do
    it "removes the scholarship and redirects to the registrants page with a notice" do
      expect {
        delete scholarship_path(scholarship)
      }.to change(Scholarship, :count).by(-1)

      expect(response).to redirect_to(registrants_event_path(event))
      expect(flash[:notice]).to eq("Scholarship removed.")
    end

    it "returns to the recipients page when deleted from there" do
      delete scholarship_path(scholarship, return_to: "recipients", participant: registration.slug)

      expect(response).to redirect_to(recipients_event_path(event, anchor: "participant-#{registration.slug}"))
    end
  end

  describe "PATCH /scholarships/:id/toggle_tasks" do
    let(:tasks_status_id) { ActionView::RecordIdentifier.dom_id(scholarship, :tasks_status) }

    it "flips the tasks-completed flag without affecting the allocation amount" do
      patch toggle_tasks_scholarship_path(scholarship)

      expect(scholarship.reload.tasks_completed?).to be(false)
      expect(allocation.reload.amount).to eq(5000)
    end

    it "flips an outstanding scholarship to completed without affecting the allocation" do
      scholarship.update!(tasks_completed: false)

      patch toggle_tasks_scholarship_path(scholarship)

      expect(scholarship.reload.tasks_completed?).to be(true)
      expect(allocation.reload.amount).to eq(5000)
    end

    it "replaces just the status pill in response to a turbo-stream request" do
      patch toggle_tasks_scholarship_path(scholarship),
            headers: { "Accept" => "text/vnd.turbo-stream.html" }

      expect(response.media_type).to eq("text/vnd.turbo-stream.html")
      expect(response.body).to include(%(<turbo-stream action="replace" target="#{tasks_status_id}">))
      expect(response.body).to include("Tasks outstanding")
    end

    it "redirects back to the recipients page for a non-Turbo request" do
      patch toggle_tasks_scholarship_path(scholarship)

      expect(response).to redirect_to(recipients_event_path(event))
    end

    context "as a non-admin" do
      let(:member) { create(:user, :with_person) }

      before { sign_in member }

      it "is not authorized and leaves the scholarship unchanged" do
        patch toggle_tasks_scholarship_path(scholarship)

        expect(response).to redirect_to(root_path)
        expect(scholarship.reload.tasks_completed?).to be(true)
      end
    end
  end
end

RSpec.describe "GET /scholarships (index)", type: :request do
  let(:admin) { create(:user, :admin) }

  describe "authorization" do
    it "redirects non-admins away from the index" do
      sign_in create(:user)
      get scholarships_path
      expect(response).to redirect_to(root_path)
    end
  end

  context "as an admin" do
    before { sign_in admin }

    it "renders a grid grouped by funder and grant, with each derived column" do
      org = create(:organization, name: "Prevail")
      create(:address, addressable: org, city: "Stockton", state: "CA")
      recipient = create(:person, first_name: "Carmen", last_name: "Gomez")
      create(:affiliation, person: recipient, organization: org, type: "facilitator")
      training = create(:event, title: "TAC251", facilitator_training: true)
      create(:event_registration, registrant: recipient, event: training, status: "attended")

      funder = create(:organization, name: "JDI Foundation")
      grant = create(:grant, name: "JDI", funder: funder, amount_cents: 1_000_000)
      create(:scholarship, grant: grant, recipient: recipient, amount_cents: 150_000)

      get scholarships_path

      expect(response).to be_successful
      expect(response.body).to include("JDI Foundation")  # funder group
      expect(response.body).to include("JDI")             # grant group
      expect(response.body).to include("Carmen Gomez")    # recipient
      expect(response.body).to include("Prevail")         # program (org via facilitator affiliation)
      expect(response.body).to include("Stockton, CA")    # program location
      expect(response.body).to include("TAC251")          # attended facilitator training
      expect(response.body).to include("New")             # program status — first facilitator for the org
    end

    it "collects grant-free scholarships under an Unfunded group" do
      create(:scholarship, grant: nil, recipient: create(:person, first_name: "Jane", last_name: "Doe"))

      get scholarships_path

      expect(response.body).to include("Unfunded")
      expect(response.body).to include("Jane Doe")
    end

    it "renders the shared report filters and the scholarship summary" do
      training = create(:event, facilitator_training: true, cost_cents: 50_000, start_date: Date.current)
      recipient = create(:person)
      reg = create(:event_registration, event: training, registrant: recipient, status: "attended")
      award = create(:scholarship, recipient: recipient, amount_cents: 4_000, grant: create(:grant))
      create(:allocation, source: award, allocatable: reg, amount: 4_000)

      get scholarships_path
      expect(response.body).to include("Time period", "Abbreviation", "Funder")
      expect(response.body).to include("Summary", "Total awarded")
    end

    it "narrows the list to a selected funder" do
      keep = create(:organization, name: "Keep Foundation")
      drop = create(:organization, name: "Drop Foundation")
      create(:scholarship, grant: create(:grant, funder: keep), recipient: create(:person, first_name: "Kept", last_name: "One"))
      create(:scholarship, grant: create(:grant, funder: drop), recipient: create(:person, first_name: "Dropped", last_name: "Two"))

      get scholarships_path(funder_sgid: keep.to_signed_global_id.to_s)

      expect(response.body).to include("Kept One")
      expect(response.body).not_to include("Dropped Two")
    end

    describe "status filter" do
      def training(survey_open: true)
        event = create(:event, facilitator_training: true, cost_cents: 50_000)
        callout = event.registration_ticket_callouts.create!(builtin_key: "scholarship", title: "Scholarship", callout_type: "action")
        callout.registration_ticket_callout_forms.create!(form: create(:form, role: "recipient_survey"),
                                                         display_from: survey_open ? 1.day.ago : 1.day.from_now)
        event
      end

      def award_for(first_name, survey_completed_at: nil, agreement_response_status: "accepted", survey_open: true)
        recipient = create(:person, first_name: first_name, last_name: "Recipient")
        registration = create(:event_registration, registrant: recipient, event: training(survey_open:),
                              post_survey_completed_at: survey_completed_at)
        award = create(:scholarship, recipient: recipient, amount_cents: 4_000, grant: create(:grant), agreement_response_status: agreement_response_status)
        create(:allocation, source: award, allocatable: registration, amount: 4_000)
        award
      end

      before do
        award_for("Filled", survey_completed_at: Time.find_zone(Event::PROGRAM_ZONE).local(2026, 11, 2, 12))
        award_for("Pending")
        award_for("Unsigned", agreement_response_status: "pending")
        award_for("Upcoming", survey_open: false)
        award_for("Declined", agreement_response_status: "declined")
        create(:scholarship, grant: create(:grant), recipient: create(:person, first_name: "Grantonly", last_name: "Recipient"))
      end

      it "shows each award's survey status" do
        get scholarships_path

        expect(response.body).to include("Survey", "Filled out November 2, 2026", "Survey not open yet")
      end

      it "lists only recipients who filled out the survey" do
        get scholarships_path(scholarship: "survey_done")

        expect(response.body).to include("Filled Recipient")
        expect(response.body).not_to include("Pending Recipient", "Declined Recipient", "Grantonly Recipient")
      end

      it "lists only recipients whose survey is open and not filled out" do
        get scholarships_path(scholarship: "survey_not_done")

        expect(response.body).to include("Pending Recipient")
        expect(response.body).not_to include("Filled Recipient", "Unsigned Recipient", "Upcoming Recipient",
                                             "Declined Recipient", "Grantonly Recipient")
      end

      it "shares the roster's agreement and tasks options" do
        get scholarships_path(scholarship: "not_agreed")

        expect(response.body).to include("Unsigned Recipient", "Grantonly Recipient")
        expect(response.body).not_to include("Filled Recipient", "Pending Recipient", "Declined Recipient")
      end

      it "reads the survey off the last registration in a transfer chain" do
        award = award_for("Moved")
        origin = award.reload.allocation.allocatable
        middle = create(:event_registration, registrant: award.recipient, event: training, transferred_from_registration: origin)
        create(:event_registration, registrant: award.recipient, event: training,
               transferred_from_registration: middle, post_survey_completed_at: Time.current)
        origin.update_columns(status: "transferred")
        middle.update_columns(status: "transferred")

        get scholarships_path(scholarship: "survey_done")

        expect(response.body).to include("Moved Recipient")
      end
    end

    it "narrows the list to every period of one grant" do
      funder = create(:organization)
      grant = create(:grant, name: "Annual Fund", funder: funder)
      last_year = create(:grant_period, grant:, funds_received_on: 1.year.ago.to_date)
      create(:scholarship, grant:, recipient: create(:person, first_name: "This", last_name: "Year"))
      create(:scholarship, grant_period: last_year, recipient: create(:person, first_name: "Last", last_name: "Year"))
      create(:scholarship, grant: create(:grant, name: "Capacity Grant", funder: funder), recipient: create(:person, first_name: "Other", last_name: "Grant"))
      create(:scholarship, grant: create(:grant, name: "Annual Fund"), recipient: create(:person, first_name: "Other", last_name: "Funder"))

      get scholarships_path(grant_id: grant.id)

      expect(response.body).to include("This Year", "Last Year")
      expect(response.body).not_to include("Other Grant", "Other Funder")
      expect(response.body).to include(%(<option selected="selected" value="#{grant.id}">))
    end

    it "links a grant group's grant back to the scholarship index via from_scholarships" do
      grant = create(:grant, name: "Marisla")
      create(:scholarship, grant: grant)

      get scholarships_path

      expect(response.body).to include(grant_path(grant, from_scholarships: true))
    end

    it "filters to a single recipient when recipient_id is given" do
      recipient = create(:person, first_name: "Carmen", last_name: "Gomez")
      other = create(:person, first_name: "Jane", last_name: "Doe")
      create(:scholarship, recipient: recipient)
      create(:scholarship, recipient: other)

      get scholarships_path(recipient_id: recipient.id)

      expect(response.body).to include("Filtered to")
      expect(response.body).to include("Carmen Gomez")
      expect(response.body).not_to include("Jane Doe")
    end
  end
end

RSpec.describe "/scholarships (grant-funded flow)", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:funder) { create(:organization, name: "Helping Hands") }
  let(:grant) { create(:grant, funder:, amount_cents: 100_000) }
  let(:recipient) { create(:person, first_name: "Bob", last_name: "Barker") }

  before { sign_in admin }

  describe "GET /scholarships/new?grant_period_id=" do
    it "renders the grant-funded form showing the funder" do
      get new_scholarship_path(grant_period_id: grant.grant_periods.first.id, return_to: "grant_show")
      expect(response).to be_successful
      expect(response.body).to include("Funder")
      expect(response.body).to include("Helping Hands")
    end
  end

  describe "POST /scholarships?grant_period_id=" do
    let(:valid_params) do
      { scholarship: { recipient_id: recipient.id, amount_dollars: "250" } }
    end

    it "creates a grant-funded scholarship and returns to the grant show page" do
      expect {
        post scholarships_path(grant_period_id: grant.grant_periods.first.id, return_to: "grant_show"), params: valid_params
      }.to change(Scholarship, :count).by(1)

      scholarship = Scholarship.last
      expect(scholarship.grant).to eq(grant)
      expect(scholarship.recipient).to eq(recipient)
      expect(scholarship.amount_cents).to eq(25_000)
      expect(response).to redirect_to(grant_path(grant))
    end

    it "returns to the grant edit page when launched from there" do
      post scholarships_path(grant_period_id: grant.grant_periods.first.id, return_to: "grant_edit"), params: valid_params
      expect(response).to redirect_to(edit_grant_path(grant))
    end

    it "rejects an amount that exceeds the grant's available funds" do
      expect {
        post scholarships_path(grant_period_id: grant.grant_periods.first.id, return_to: "grant_show"),
             params: { scholarship: { recipient_id: recipient.id, amount_dollars: "1500" } }
      }.not_to change(Scholarship, :count)
      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  describe "PATCH /scholarships/:id with grant return context" do
    let(:scholarship) { create(:scholarship, grant:, recipient:, amount_cents: 10_000) }

    it "updates and returns to the grant show page" do
      patch scholarship_path(scholarship, return_to: "grant_show"),
            params: { scholarship: { amount_dollars: "300" } }
      expect(scholarship.reload.amount_cents).to eq(30_000)
      expect(response).to redirect_to(grant_path(grant))
    end

    it "re-renders the form with the validation error shown when the amount exceeds the grant" do
      patch scholarship_path(scholarship, return_to: "grant_show"),
            params: { scholarship: { amount_dollars: "5000" } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("prevented this scholarship from being saved")
      expect(response.body).to include("is more than the", "left in")
    end
  end

  describe "grant pages list associated scholarships" do
    it "shows the scholarship on the grant show page" do
      create(:scholarship, grant:, recipient:, amount_cents: 10_000)
      get grant_path(grant)
      expect(response.body).to include("Bob Barker")
      expect(response.body).to include("Add scholarship")
    end
  end
end

# A scholarship can be both event-funded (an allocation against a registration)
# and grant-funded. Navigation must follow the context the user came from —
# carried via the return_to param — rather than always preferring the event.
RSpec.describe "Scholarships (grant + event dual context)", type: :request do
  let(:admin)        { create(:user, :with_person, super_user: true) }
  let(:event)        { create(:event, cost_cents: 10_000) }
  let(:registration) { create(:event_registration, event: event) }
  let(:grant)        { create(:grant, amount_cents: 100_000) }
  let(:scholarship) do
    create(:scholarship, recipient: registration.registrant, grant: grant,
           amount_cents: 5_000, tasks_completed: true)
  end
  let!(:allocation) { create(:allocation, source: scholarship, allocatable: registration, amount: 5_000) }

  before { sign_in admin }

  describe "arriving from the grant page (return_to=grant_show)" do
    it "renders a back link to the grant, not the event registration" do
      get edit_scholarship_path(scholarship, return_to: "grant_show")

      expect(response).to have_http_status(:success)
      expect(response.body).to include("href=\"#{grant_path(grant)}\"")
    end

    it "returns to the grant page on destroy" do
      delete scholarship_path(scholarship, return_to: "grant_show")
      expect(response).to redirect_to(grant_path(grant))
    end
  end

  describe "arriving from the event registration (no grant context)" do
    it "returns to the event registrants page on destroy" do
      delete scholarship_path(scholarship)
      expect(response).to redirect_to(registrants_event_path(event))
    end
  end
end
