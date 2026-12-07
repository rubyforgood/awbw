require "rails_helper"

RSpec.describe "Events::Registrations", type: :request do
  let(:user) { create(:user, :with_person) }
  let(:event) { create(:event) }

  before { sign_in user }

  let(:turbo_headers) { { "Accept" => "text/vnd.turbo-stream.html" } }

  describe "GET /registration/:slug" do
    let(:admin) { create(:user, :with_person, super_user: true) }
    let(:other_user) { create(:user, :with_person) }
    let!(:registration) { create(:event_registration, event: event, registrant: user.person) }

    context "as the registrant (owner)" do
      it "shows the registration ticket" do
        get registration_ticket_path(registration.slug)
        expect(response).to have_http_status(:success)
      end

      it "notes a transfer out and links to the new registration's ticket" do
        destination = create(:event_registration, event: create(:event), registrant: user.person)
        registration.update!(status: "transferred_out")
        destination.update!(transferred_from_registration: registration)

        get registration_ticket_path(registration.slug)

        expect(response.body).to include("You transferred out")
        expect(response.body).to include(registration_ticket_path(destination.slug))
      end

      it "offers the Pay button when a balance carries into a free event" do
        source = create(:event_registration, event: create(:event, cost_cents: 10_000), registrant: user.person, status: "transferred_out")
        incoming = create(:event_registration, event: create(:event, cost_cents: 0), registrant: user.person,
          transferred_from_registration: source)

        get registration_ticket_path(incoming.slug)

        expect(response.body).to include("Pay with Credit Card")
      end

      it "removes the Pay button on a transferred-out ticket (a normal unpaid reg keeps it) (#1944)" do
        paid_event = create(:event, cost_cents: 10_000)
        reg = create(:event_registration, event: paid_event, registrant: user.person)

        # A normal unpaid reg shows the Pay button.
        get registration_ticket_path(reg.slug)
        expect(response.body).to include("Pay with Credit Card")

        destination = create(:event_registration, event: create(:event), registrant: user.person)
        reg.update!(status: "transferred_out")
        destination.update!(transferred_from_registration: reg)

        get registration_ticket_path(reg.slug)
        expect(response.body).not_to include("Pay with Credit Card")
        # …but still points them to the new registration.
        expect(response.body).to include(registration_ticket_path(destination.slug))
      end

      it "notes a transfer in and links back to the original registration's ticket" do
        source = create(:event_registration, event: create(:event), registrant: user.person, status: "transferred_out")
        registration.update!(transferred_from_registration: source)

        get registration_ticket_path(registration.slug)

        expect(response.body).to include("You transferred into")
        expect(response.body).to include(registration_ticket_path(source.slug))
      end

      it "shows a middle stop as transferred out, pointing at the latest registration" do
        source = create(:event_registration, event: create(:event), registrant: user.person, status: "transferred_out")
        registration.update!(transferred_from_registration: source, status: "transferred_out")
        latest = create(:event_registration, event: create(:event), registrant: user.person,
          transferred_from_registration: registration)

        get registration_ticket_path(registration.slug)

        expect(response.body).to include("You transferred out of")
        expect(response.body).not_to include("You transferred into")
        expect(response.body).to include(registration_ticket_path(latest.slug))

        get registration_ticket_path(source.slug)

        expect(response.body).to include(registration_ticket_path(latest.slug))
      end

      it "tells a registrant sent back to an earlier registration where they went" do
        origin = create(:event_registration, event: create(:event), registrant: user.person)
        registration.update_columns(status: "transferred_out", returned_to_registration_id: origin.id)

        get registration_ticket_path(registration.slug)

        expect(response.body).to include("You went back to")
        expect(response.body).to include(registration_ticket_path(origin.slug))
      end

      context "with registration form answers on the original registration" do
        let(:source_event) { create(:event) }
        let(:source) { create(:event_registration, event: source_event, registrant: user.person, status: "transferred_out") }
        let(:form) { create(:form) }

        before do
          create(:event_form, event: source_event, form: form)
          create(:event_form, event: event, form: create(:form))
          create(:form_submission, person: user.person, form: form, event: source_event)
          registration.update!(transferred_from_registration: source)
        end

        it "links a transferred-in ticket to the answers on the original registration" do
          get registration_ticket_path(registration.slug)

          expect(response.body).to include("View your form responses")
          expect(response.body).to include(event_public_registration_path(source_event, reg: source.slug))
        end

        it "keeps the link on the new event's answers when they registered there too" do
          create(:form_submission, person: user.person, form: event.registration_form, event: event)

          get registration_ticket_path(registration.slug)

          expect(response.body).to include(event_public_registration_path(event, reg: registration.slug))
          expect(response.body).not_to include(event_public_registration_path(source_event, reg: source.slug))
        end
      end
    end

    context "as an admin" do
      before { sign_in admin }

      it "shows the registration ticket" do
        get registration_ticket_path(registration.slug)
        expect(response).to have_http_status(:success)
      end
    end

    context "as another user" do
      before { sign_in other_user }

      it "shows the registration ticket (slug is authorization)" do
        get registration_ticket_path(registration.slug)
        expect(response).to have_http_status(:success)
      end
    end

    context "as a guest" do
      before { sign_out user }

      it "shows the registration ticket (slug is authorization)" do
        get registration_ticket_path(registration.slug)
        expect(response).to have_http_status(:success)
      end

      it "tells search engines not to index the public ticket" do
        get registration_ticket_path(registration.slug)
        expect(response.headers["X-Robots-Tag"]).to include("noindex")
      end
    end

    context "built-in callouts" do
      # The ticket renders whatever built-in rows are published — no
      # facilitator-training gate. Seed them all, then publish them.
      before do
        BuiltinCallouts.seed(event)
        event.registration_ticket_callouts.builtin.each { |callout| callout.update!(hidden: false) }
      end

      it "renders the consolidated built-in callout cards for the published built-ins" do
        get registration_ticket_path(registration.slug)
        expect(response.body).to include("Your balance and payment history")
        expect(response.body).to include("Worksheets and resources for the event")
        expect(response.body).to include("Frequently asked questions")
      end

      it "omits a built-in card once its row is hidden" do
        event.registration_ticket_callouts.where(builtin_key: %w[handouts faq]).each { |callout| callout.update!(hidden: true) }
        get registration_ticket_path(registration.slug)
        expect(response.body).not_to include("Worksheets and resources for the event")
        expect(response.body).not_to include("Frequently asked questions")
      end

      it "hides every callout card on a cancelled ticket but still shows the status" do
        create(:registration_ticket_callout, event:, title: "Bring your sketchbook", hidden: false)
        registration.update!(status: "cancelled")

        get registration_ticket_path(registration.slug)

        expect(response).to have_http_status(:success)
        expect(response.body).to include("Registration cancelled")
        expect(response.body).not_to include("Your balance and payment history")
        expect(response.body).not_to include("Frequently asked questions")
        expect(response.body).not_to include("Bring your sketchbook")
      end
    end

    context "with an invalid slug" do
      it "returns 404" do
        get registration_ticket_path("nonexistent-slug")
        expect(response).to have_http_status(:not_found)
      end
    end
  end

  describe "GET /registration/:slug/invoice" do
    let(:event) { create(:event, title: "AWBW 2-Day Art Facilitator Training", cost_cents: 150_000) }
    let!(:registration) { create(:event_registration, event: event, registrant: user.person) }

    it "renders the invoice for the registrant" do
      get registration_invoice_path(registration.slug)

      expect(response).to have_http_status(:success)
      expect(response.body).to include("INVOICE")
      expect(response.body).to include("AWBW 2-Day Art Facilitator Training")
      expect(response.body).to include("$1,500")
    end

    it "tracks a view event carrying the event and registration" do
      expect(Analytics::AhoyTracker).to receive(:track_event)
        .with(anything, "view.invoices", { event_id: event.id, registration_id: registration.id })
      get registration_invoice_path(registration.slug)
    end

    it "shows the balance due once a scholarship or payment is applied" do
      scholarship = create(:scholarship, recipient: registration.registrant, amount_cents: 60_000)
      create(:allocation, source: scholarship, allocatable: registration, amount: 60_000)

      get registration_invoice_path(registration.slug)
      expect(response.body).to include("Scholarship")
      expect(response.body).to include("Balance due")
      expect(response.body).to include("$900")  # $1,500 charged − $600 scholarship
    end

    it "defaults the eyebrow to the ticket" do
      get registration_invoice_path(registration.slug)
      expect(response.body).to include(registration_ticket_path(registration.slug))
      expect(response.body).to include("Back to ticket")
    end

    it "returns to the payment callout when reached from payment" do
      get registration_invoice_path(registration.slug, return_to: "payment")
      expect(response.body).to include(registration_payment_path(registration.slug))
      expect(response.body).to include("Back to payment")
    end

    context "as a guest" do
      before { sign_out user }

      it "renders the invoice (slug is authorization)" do
        get registration_invoice_path(registration.slug)
        expect(response).to have_http_status(:success)
      end
    end

    context "for a free event" do
      let(:event) { create(:event, cost_cents: 0) }

      it "redirects to the ticket (nothing to invoice)" do
        get registration_invoice_path(registration.slug)
        expect(response).to redirect_to(registration_ticket_path(registration.slug))
      end
    end

    context "with an invalid slug" do
      it "returns 404" do
        get registration_invoice_path("nonexistent-slug")
        expect(response).to have_http_status(:not_found)
      end
    end
  end

  describe "GET /registration/:slug/receipt" do
    let(:event) { create(:event, title: "AWBW 2-Day Art Facilitator Training", cost_cents: 150_000) }
    let!(:registration) { create(:event_registration, event: event, registrant: user.person) }

    context "when paid in full" do
      before { create(:allocation, allocatable: registration, amount: 150_000) }

      it "renders the receipt with a zero balance" do
        get registration_receipt_path(registration.slug)

        expect(response).to have_http_status(:success)
        expect(response.body).to include("RECEIPT")
        expect(response.body).to include("Paid in full")
        expect(response.body).to include("AWBW 2-Day Art Facilitator Training")
        expect(response.body).to include("Balance due")
      end

      context "as a guest" do
        before { sign_out user }

        it "renders the receipt (slug is authorization)" do
          get registration_receipt_path(registration.slug)
          expect(response).to have_http_status(:success)
        end
      end
    end

    it "redirects to the ticket when a balance is still due" do
      get registration_receipt_path(registration.slug)
      expect(response).to redirect_to(registration_ticket_path(registration.slug))
    end

    context "for a free event" do
      let(:event) { create(:event, cost_cents: 0) }

      it "redirects to the ticket (nothing to receipt)" do
        get registration_receipt_path(registration.slug)
        expect(response).to redirect_to(registration_ticket_path(registration.slug))
      end
    end

    context "with an invalid slug" do
      it "returns 404" do
        get registration_receipt_path("nonexistent-slug")
        expect(response).to have_http_status(:not_found)
      end
    end
  end

  describe "GET /registration/:slug/scholarship" do
    let(:event) { create(:event, cost_cents: 150_000) }
    let!(:registration) { create(:event_registration, event: event, registrant: user.person) }

    it "redirects to the ticket when nothing was requested or awarded" do
      get registration_scholarship_path(registration.slug)
      expect(response).to redirect_to(registration_ticket_path(registration.slug))
    end

    it "shows a pending state when a scholarship was requested but not awarded" do
      registration.update!(scholarship_requested: true)
      get registration_scholarship_path(registration.slug)
      expect(response).to have_http_status(:success)
      expect(response.body).to include("Scholarship requested")
    end

    it "shows the award amount, funder, criteria, and tasks when awarded via a grant" do
      grant = create(:grant)
      scholarship = create(:scholarship, grant: grant, amount_cents: 75_000)
      create(:allocation, source: scholarship, allocatable: registration, amount: 75_000)

      get registration_scholarship_path(registration.slug)

      expect(response).to have_http_status(:success)
      expect(response.body).to include("$750")
      expect(response.body).to include(grant.funder_name)
      expect(response.body).to include("Eligibility criteria")
      expect(response.body).to include("Tasks to complete")
    end

    it "links to the registrant's form responses when a submission is on file" do
      registration.update!(scholarship_requested: true)
      form = create(:form)
      create(:event_form, event: event, form: form, role: "registration")
      create(:form_submission, :with_event, event: event, person: registration.registrant, form: form)

      get registration_scholarship_path(registration.slug)

      expect(response.body).to include("Review your form responses")
      expect(response.body).to include(event_public_registration_path(event, reg: registration.slug))
    end

    it "links a transferred-in recipient to the answers on the original registration" do
      source_event = create(:event)
      source = create(:event_registration, event: source_event, registrant: registration.registrant, status: "transferred_out")
      registration.update!(transferred_from_registration: source)
      create(:allocation, source: create(:scholarship, recipient: source.registrant), allocatable: source, amount: 1_000)
      form = create(:form)
      create(:event_form, event: source_event, form: form)
      create(:form_submission, person: registration.registrant, form: form, event: source_event)

      get registration_scholarship_path(registration.slug)

      expect(response.body).to include("Review your form responses")
      expect(response.body).to include(event_public_registration_path(source_event, reg: source.slug))
    end

    it "omits the form-responses link when the registrant has no submission" do
      registration.update!(scholarship_requested: true)

      get registration_scholarship_path(registration.slug)

      expect(response.body).not_to include("Review your form responses")
    end

    it "shows an admin edit-scholarship link and a back-to-scholarship eyebrow when reached from there" do
      scholarship = create(:scholarship, amount_cents: 75_000)
      create(:allocation, source: scholarship, allocatable: registration, amount: 75_000)

      sign_in create(:user, :with_person, super_user: true)
      get registration_scholarship_path(registration.slug, return_to: "scholarship")

      expect(response.body).to include("Edit scholarship")
      expect(response.body).to include("Back to scholarship")
      expect(response.body).to include(edit_scholarship_path(scholarship))
    end

    it "keeps the default ticket eyebrow for a registrant even with the scholarship origin" do
      scholarship = create(:scholarship, amount_cents: 75_000)
      create(:allocation, source: scholarship, allocatable: registration, amount: 75_000)

      get registration_scholarship_path(registration.slug, return_to: "scholarship")

      expect(response.body).to include("Back to ticket")
      expect(response.body).not_to include("Back to scholarship")
      expect(response.body).not_to include("Edit scholarship")
    end
  end

  describe "GET /registration/:slug/faq" do
    let!(:registration) { create(:event_registration, event: event, registrant: user.person) }
    before do
      BuiltinCallouts.seed(event)
      event.registration_ticket_callouts.find_by(builtin_key: "faq").update!(hidden: false)
    end

    it "renders the training FAQ with the folded-in contact link" do
      get registration_faq_path(registration.slug)
      expect(response).to have_http_status(:success)
      expect(response.body).to include("Frequently asked questions")
      expect(response.body).to include("Is the training trauma-informed?")
      expect(response.body).to include("Still have questions?")
      expect(response.body).to include(contact_us_path)
    end
  end

  describe "GET /registration/:slug/payment" do
    let!(:registration) { create(:event_registration, event: event, registrant: user.person) }

    it "shows the allocation ledger, balance due, and check instructions" do
      create(:allocation, allocatable: registration, amount: 500)
      get registration_payment_path(registration.slug)
      expect(response).to have_http_status(:success)
      expect(response.body).to include("Payment history")
      expect(response.body).to include("Amount due")
      expect(response.body).to include("Pay with Credit Card")
      expect(response.body).to include("Itemized invoice for this registration")
      expect(response.body).to include("Prefer to pay by check?")
      expect(response.body).to include("A Window Between Worlds")
    end

    it "hides the pay button and check instructions once paid in full" do
      create(:allocation, allocatable: registration, amount: event.cost_cents)
      get registration_payment_path(registration.slug)
      expect(response.body).not_to include("Pay with Credit Card")
      expect(response.body).not_to include("Prefer to pay by check?")
    end

    it "always links to the invoice, returning to payment" do
      get registration_payment_path(registration.slug)
      expect(response.body).to include(registration_invoice_path(registration.slug, return_to: "payment"))
    end

    it "links the W-9 to its resource page before any payment, returning to payment" do
      w9 = create(:resource, title: "W-9", kind: "Form")
      BuiltinCallouts.seed(event)

      get registration_payment_path(registration.slug)
      expect(response.body).to include(registration_resource_path(registration.slug, w9, return_to: "payment"))
      expect(response.body).not_to include("/documents/awbw-w9.pdf")
    end

    it "shows a locked receipt card until an actual payment settles the balance" do
      get registration_payment_path(registration.slug)
      expect(response.body).to include("Available once your payment is received in full")
    end

    it "drops the W-9 when the payment callout's resource is removed" do
      w9 = create(:resource, title: "W-9", kind: "Form")
      BuiltinCallouts.seed(event)
      event.registration_ticket_callouts.find_by(builtin_key: "payment").resources.destroy_all
      get registration_payment_path(registration.slug)
      expect(response.body).not_to include(registration_resource_path(registration.slug, w9, return_to: "payment"))
    end

    it "omits the receipt link until the balance is paid in full" do
      get registration_payment_path(registration.slug)
      expect(response.body).not_to include(registration_receipt_path(registration.slug))
    end

    it "links to the receipt once paid in full, returning to payment" do
      create(:allocation, allocatable: registration, amount: event.cost_cents)
      get registration_payment_path(registration.slug)
      expect(response.body).to include(registration_receipt_path(registration.slug, return_to: "payment"))
    end
  end

  describe "GET /registration/:slug/certificate" do
    let!(:registration) { create(:event_registration, event: event, registrant: user.person) }

    it "shows the pending unlock conditions when the certificate is not yet available" do
      get registration_certificate_path(registration.slug)
      expect(response).to have_http_status(:success)
      expect(response.body).to include("unlocks once these are met")
    end

    it "renders the certificate once the training is complete and attended" do
      event.update!(start_date: 3.days.ago, end_date: 2.days.ago)
      registration.update!(status: "attended")
      get registration_certificate_path(registration.slug)
      expect(response).to have_http_status(:success)
      expect(response.body).to include("Certificate of completion")
      expect(response.body).to include(registration.registrant.full_name)
    end
  end

  describe "GET /registration/:slug/ce" do
    let!(:registration) { create(:event_registration, event: event, registrant: user.person) }

    it "shows status, cost, and the license number on file, read-only with an edit link" do
      event.update!(ce_hours_offered: 6, ce_hours_cost_cents: 15_000)
      license = create(:professional_license, person: registration.registrant, number: "LIC123")
      create(:continuing_education_registration, event_registration: registration, professional_license: license, hours: 6)
      get registration_ce_path(registration.slug)
      expect(response).to have_http_status(:success)
      # License on file but unpaid → the badge shows the balance due.
      expect(response.body).to include("$150 due")
      expect(response.body).to include("Hours")
      expect(response.body).to include("$150")
      expect(response.body).to include("LIC123")
      # Read-only by default: the form is not rendered, just an Edit link that flips to it.
      expect(response.body).to include("editing=license")
      expect(response.body).not_to include("Save changes")
    end

    it "flips to the editable form when reached with ?editing=license" do
      license = create(:professional_license, person: registration.registrant, number: "LIC123")
      create(:continuing_education_registration, event_registration: registration, professional_license: license, hours: 6)
      get registration_ce_path(registration.slug, editing: "license")
      expect(response.body).to include("Save changes")
      expect(response.body).to include("Cancel")
    end

    it "shows blank license fields and a needs-license prompt when nothing is on file yet" do
      license = create(:professional_license, :placeholder, person: registration.registrant)
      create(:continuing_education_registration, event_registration: registration, professional_license: license, hours: 6)
      get registration_ce_path(registration.slug)
      expect(response.body).to include("License type")
      expect(response.body).to include("Your license number")
      expect(response.body).to include("Needs license #")
      expect(response.body).to include("title=\"We need your license type and number to issue your CE certificate.\"")
      expect(response.body).to include("Save changes")
      # Nothing on file yet, so there's no read-only value to edit or cancel back to.
      expect(response.body).not_to include("editing=license")
      expect(response.body).not_to include(">Cancel<")
    end

    it "shows an admin jump link to the CE registration only to admins" do
      ce = create(:continuing_education_registration, event_registration: registration,
        professional_license: create(:professional_license, :placeholder, person: registration.registrant), hours: 6)

      get registration_ce_path(registration.slug)
      expect(response.body).not_to include(edit_continuing_education_registration_path(ce))

      sign_in create(:user, :with_person, super_user: true)
      get registration_ce_path(registration.slug)
      expect(response.body).to include(edit_continuing_education_registration_path(ce))
    end

    it "lets an admin preview the paid (Approved) state with ?admin=true" do
      event.update!(ce_hours_offered: 6, ce_hours_cost_cents: 15_000)
      license = create(:professional_license, person: registration.registrant, number: "LIC123")
      create(:continuing_education_registration, event_registration: registration, professional_license: license, hours: 6)

      sign_in create(:user, :with_person, super_user: true)
      get registration_ce_path(registration.slug, admin: "true")
      expect(response.body).to include("Approved")
      expect(response.body).not_to include("$150 due")
    end

    it "ignores ?admin=true for a registrant (no access)" do
      event.update!(ce_hours_offered: 6, ce_hours_cost_cents: 15_000)
      license = create(:professional_license, person: registration.registrant, number: "LIC123")
      create(:continuing_education_registration, event_registration: registration, professional_license: license, hours: 6)

      get registration_ce_path(registration.slug, admin: "true")
      expect(response.body).to include("$150 due")
      expect(response.body).not_to include("Approved")
    end

    it "points the eyebrow back to the CE registration when reached from there" do
      ce = create(:continuing_education_registration, event_registration: registration,
        professional_license: create(:professional_license, :placeholder, person: registration.registrant), hours: 6)

      sign_in create(:user, :with_person, super_user: true)
      get registration_ce_path(registration.slug, return_to: "ce_registration")
      expect(response.body).to include("Back to CE registration")
      expect(response.body).to include(edit_continuing_education_registration_path(ce))
    end

    it "keeps the default ticket eyebrow for a registrant even with the ce_registration origin" do
      create(:continuing_education_registration, event_registration: registration,
        professional_license: create(:professional_license, :placeholder, person: registration.registrant), hours: 6)

      get registration_ce_path(registration.slug, return_to: "ce_registration")
      expect(response.body).to include("Back to ticket")
      expect(response.body).not_to include("Back to CE registration")
    end
  end

  describe "POST /registration/:slug/ce/license" do
    let!(:registration) { create(:event_registration, event: event, registrant: user.person) }

    it "saves the license type, number, issuing state, and expiry entered on the callout" do
      license = create(:professional_license, :placeholder, person: registration.registrant)
      create(:continuing_education_registration, event_registration: registration, professional_license: license, hours: 6)

      post registration_ce_license_path(registration.slug),
        params: { license_kind: "LMFT", license_number: "7788",
          license_issuing_state: "CA", license_expires_on: "2027-01-31" }

      expect(response).to redirect_to(registration_ce_path(registration.slug))
      saved = registration.continuing_education_registrations.first.professional_license
      expect(saved.kind).to eq("LMFT")
      expect(saved.number).to eq("7788")
      expect(saved.issuing_state).to eq("CA")
      expect(saved.expires_on).to eq(Date.new(2027, 1, 31))
    end

    it "refuses to change the license once the certificate is issued" do
      license = create(:professional_license, person: registration.registrant, kind: "LMFT", number: "111")
      create(:continuing_education_registration, event_registration: registration, professional_license: license,
        hours: 6, certificate_sent_at: Time.current)

      post registration_ce_license_path(registration.slug), params: { license_kind: "LCSW", license_number: "999" }

      expect(license.reload).to have_attributes(kind: "LMFT", number: "111")
      expect(flash[:alert]).to match(/certificate has been issued/)
    end
  end

  describe "POST /registration/:slug/ce/request" do
    let(:event) { create(:event, ce_hours_offered: 6, ce_hours_cost_cents: 12_000) }
    let!(:registration) { create(:event_registration, event: event, registrant: user.person) }

    it "opts the registrant into CE and creates the registration" do
      expect {
        post registration_ce_request_path(registration.slug)
      }.to change { registration.reload.continuing_education_registrations.count }.from(0).to(1)

      expect(registration.reload.ce_registered?).to be(true)
      expect(response).to redirect_to(registration_ce_path(registration.slug))
    end
  end

  describe "GET /registration/:slug/handouts" do
    let!(:registration) { create(:event_registration, event: event, registrant: user.person) }

    it "links each handout to its registrant resource page, returning to handouts" do
      handout = create(:resource, title: "Aha Moments", kind: "Handout")
      BuiltinCallouts.seed(event) # materialize the handouts callout, linking the resource
      event.registration_ticket_callouts.find_by(builtin_key: "handouts").update!(hidden: false)
      get registration_handouts_path(registration.slug)
      expect(response).to have_http_status(:success)
      expect(response.body).to include(registration_resource_path(registration.slug, handout, return_to: "handouts"))
    end

    it "shows a placeholder when no handouts are present" do
      create(:registration_ticket_callout, event:, builtin_key: "handouts", hidden: false)
      get registration_handouts_path(registration.slug)
      expect(response.body).to include("Training handouts will be available here soon.")
    end
  end

  describe "GET /registration/:slug/resource/:resource_id" do
    let!(:registration) { create(:event_registration, event: event, registrant: user.person) }

    it "renders the resource with a back-to-ticket link and a download button" do
      resource = create(:resource, title: "Aha Moments", kind: "Handout")
      create(:downloadable_asset, owner: resource)

      get registration_resource_path(registration.slug, resource)

      expect(response).to have_http_status(:success)
      expect(response.body).to include("Aha Moments")
      expect(response.body).to include(registration_ticket_path(registration.slug))
      expect(response.body).to include(rails_blob_path(resource.downloadable_asset.file, only_path: true))
    end

    it "is reachable by slug without logging in" do
      resource = create(:resource, title: "Aha Moments", kind: "Handout")

      get registration_resource_path(registration.slug, resource)

      expect(response).to have_http_status(:success)
    end

    it "returns to the handouts callout with a 'Handouts detail' header when reached from handouts" do
      resource = create(:resource, title: "Aha Moments", kind: "Handout")

      get registration_resource_path(registration.slug, resource, return_to: "handouts")

      expect(response.body).to include(registration_handouts_path(registration.slug))
      expect(response.body).to include("Back to handouts")
      expect(response.body).not_to include("Back to ticket")
      expect(response.body).to include("Handouts detail")
      expect(response.body).to include("Aha Moments")
    end

    it "returns to the payment callout with a 'Payment detail' header when reached from payment" do
      resource = create(:resource, title: "W-9", kind: "Form")

      get registration_resource_path(registration.slug, resource, return_to: "payment")

      expect(response.body).to include(registration_payment_path(registration.slug))
      expect(response.body).to include("Back to payment")
      expect(response.body).to include("Payment detail")
      expect(response.body).to include("W-9")
    end
  end

  describe "GET /registration/:slug/videoconference" do
    let(:event) do
      create(:event, start_date: 6.days.from_now, end_date: 6.days.from_now + 2.hours,
                     videoconference_url: "https://awbw.zoom.us/j/88285411273",
                     videoconference_label: "Zoom", videoconference_passcode: "secret123")
    end
    # The videoconference callout's drip date has passed and the registrant
    # intends to pay → the connection details are visible.
    let!(:videoconference_callout) do
      create(:registration_ticket_callout, event:, builtin_key: "videoconference", display_from: 1.day.ago)
    end
    let!(:registration) { create(:event_registration, event: event, registrant: user.person, intends_to_pay: true) }

    it "shows the join link and add-to-calendar options" do
      get registration_videoconference_path(registration.slug)
      expect(response).to have_http_status(:success)
      expect(response.body).to include("https://awbw.zoom.us/j/88285411273")
      expect(response.body).to include("Add to your calendar")
      # The page passes the visible gate into #calendar_links, so the join link
      # is embedded in the calendar entry (the "Join on <domain>: <url>" form is
      # unique to the calendar details).
      expect(response.body).to include("Join on Zoom: https://awbw.zoom.us/j/88285411273")
    end

    it "shows the meeting ID parsed from the URL and the passcode" do
      get registration_videoconference_path(registration.slug)
      expect(response.body).to include("Meeting ID")
      expect(response.body).to include("882 8541 1273")
      expect(response.body).to include("Passcode")
      expect(response.body).to include("secret123")
    end

    it "withholds the link and credentials until the drip date arrives" do
      videoconference_callout.update!(display_from: 1.day.from_now)
      get registration_videoconference_path(registration.slug)
      expect(response.body).not_to include("88285411273")
      expect(response.body).not_to include("secret123")
      expect(response.body).to include("unlocks once both of these are met")
      expect(response.body).to include("Available from")

      # Nokogiri decodes the href attribute, so match the note/URL text directly.
      apple = Nokogiri::HTML.fragment(response.body).css("a").find { |a| a.text == "Apple" }
      expect(apple["href"]).to include("The videoconference join link isn't in this calendar entry yet")
      expect(apple["href"]).to include("Re-download it from the Portal")
      expect(apple["href"]).to include(registration_videoconference_url(registration.slug))
    end

    it "withholds the link and credentials until the registrant has payment access" do
      registration.update!(intends_to_pay: false)
      get registration_videoconference_path(registration.slug)
      expect(response.body).not_to include("88285411273")
      expect(response.body).not_to include("secret123")
      expect(response.body).to include("payment is on file")
    end
  end

  # The ticket page passes the registrant's own gate into #calendar_links, so the
  # join link only reaches the add-to-calendar entry once the details are visible.
  describe "GET /registration/:slug add-to-calendar videoconference gating" do
    let(:event) do
      create(:event, start_date: 6.days.from_now, end_date: 6.days.from_now + 2.hours,
                     videoconference_url: "https://awbw.zoom.us/j/88285411273",
                     videoconference_label: "Zoom", videoconference_passcode: "secret123")
    end
    let!(:videoconference_callout) do
      create(:registration_ticket_callout, event:, builtin_key: "videoconference", display_from: 1.day.ago)
    end
    let!(:registration) { create(:event_registration, event:, registrant: user.person, intends_to_pay: true) }

    it "embeds the join link in the add-to-calendar entry once the details are visible" do
      get registration_ticket_path(registration.slug)
      expect(response.body).to include("Join on Zoom: https://awbw.zoom.us/j/88285411273")
    end

    it "keeps the join link out of the add-to-calendar entry while the drip date is pending" do
      videoconference_callout.update!(display_from: 1.day.from_now)
      get registration_ticket_path(registration.slug)
      expect(response.body).not_to include("88285411273")
    end

    it "keeps the join link out of the add-to-calendar entry until the registrant has payment access" do
      registration.update!(intends_to_pay: false)
      get registration_ticket_path(registration.slug)
      expect(response.body).not_to include("88285411273")
    end
  end

  describe "POST /registration/:slug/resend_confirmation" do
    let!(:registration) { create(:event_registration, event: event, registrant: user.person) }

    it "creates notification records and redirects back" do
      expect {
        post registration_resend_confirmation_path(registration.slug)
      }.to change(Notification, :count).by(2)

      expect(Notification.last(2).map(&:kind)).to match_array(
        %w[event_registration_confirmation event_registration_confirmation_fyi]
      )
      expect(response).to redirect_to(registration_ticket_path(registration.slug))
      expect(flash[:notice]).to eq("Confirmation email sent.")
    end

    context "as a guest" do
      before { sign_out user }

      it "creates notification records (slug is authorization)" do
        expect {
          post registration_resend_confirmation_path(registration.slug)
        }.to change(Notification, :count).by(2)

        expect(response).to redirect_to(registration_ticket_path(registration.slug))
      end
    end
  end

  describe "POST /registration/:slug/cancel" do
    let!(:registration) { create(:event_registration, event: event, registrant: user.person, status: "registered") }

    it "cancels an active registration" do
      post registration_cancel_path(registration.slug)

      expect(registration.reload.status).to eq("cancelled")
      expect(response).to redirect_to(registration_ticket_path(registration.slug))
      expect(flash[:notice]).to eq("Your registration has been cancelled.")
    end

    it "does not cancel an already cancelled registration" do
      registration.update!(status: "cancelled")

      post registration_cancel_path(registration.slug)

      expect(response).to redirect_to(registration_ticket_path(registration.slug))
      expect(flash[:alert]).to eq("Registration is already cancelled.")
    end

    it "zeroes any scholarship award when cancelling" do
      costed_registration = create(:event_registration, event: create(:event, cost_cents: 50_000),
                                                         registrant: user.person, status: "registered")
      scholarship = create(:scholarship, recipient: user.person, amount_cents: 50_000)
      allocation = create(:allocation, source: scholarship, allocatable: costed_registration, amount: 50_000)

      post registration_cancel_path(costed_registration.slug)

      expect(costed_registration.reload.status).to eq("cancelled")
      expect(scholarship.reload.amount_cents).to eq(0)
      expect(allocation.reload.amount).to eq(0)
    end

    context "as a guest" do
      before { sign_out user }

      it "cancels the registration (slug is authorization)" do
        post registration_cancel_path(registration.slug)

        expect(registration.reload.status).to eq("cancelled")
        expect(response).to redirect_to(registration_ticket_path(registration.slug))
      end
    end
  end

  describe "POST /registration/:slug/reactivate" do
    let!(:registration) { create(:event_registration, event: event, registrant: user.person, status: "cancelled") }

    it "reactivates a cancelled registration" do
      post registration_reactivate_path(registration.slug)

      expect(registration.reload.status).to eq("registered")
      expect(response).to redirect_to(registration_ticket_path(registration.slug))
      expect(flash[:notice]).to eq("Your registration has been reactivated.")
    end

    it "does not reactivate an already active registration" do
      registration.update!(status: "registered")

      post registration_reactivate_path(registration.slug)

      expect(response).to redirect_to(registration_ticket_path(registration.slug))
      expect(flash[:alert]).to eq("Registration is not cancelled.")
    end

    context "as a guest" do
      before { sign_out user }

      it "reactivates the registration (slug is authorization)" do
        post registration_reactivate_path(registration.slug)

        expect(registration.reload.status).to eq("registered")
        expect(response).to redirect_to(registration_ticket_path(registration.slug))
      end
    end
  end

  describe "POST /registration/:slug/pay" do
    let(:event) { create(:event, cost_cents: 15_00) }
    let!(:registration) { create(:event_registration, event: event, registrant: user.person) }
    let(:fake_session) { double(url: "https://checkout.stripe.com/test", id: "cs_test_123") }

    before do
      fake_processor = double(checkout: fake_session)
      allow_any_instance_of(Person).to receive(:set_payment_processor)
      allow_any_instance_of(Person).to receive(:payment_processor).and_return(fake_processor)
    end

    it "redirects to Stripe Checkout when payment is due" do
      post registration_pay_path(registration.slug)

      expect(response).to redirect_to("https://checkout.stripe.com/test")
      expect(response.status).to eq(303)
    end

    it "shows an alert when no payment is due" do
      event.update!(cost_cents: 0)

      post registration_pay_path(registration.slug)

      expect(response).to redirect_to(registration_ticket_path(registration.slug))
      expect(flash[:alert]).to eq("No payment is due.")
    end
  end

  describe "GET /events/:event_id/public_registration (show)" do
    let!(:registration) { create(:event_registration, event: event, registrant: user.person) }

    before do
      form = FormBuilderService.new(
        name: "Extended Event Registration",
        sections: %i[person_identifier person_contact_info person_background professional_info marketing scholarship payment consent]
      ).call
      EventForm.create!(event: event, form: form, role: "registration")
      form = event.registration_form
      form.form_submissions.create!(person: user.person, event: event)
    end

    it "allows access with a valid slug" do
      get event_public_registration_path(event, reg: registration.slug)
      expect(response).to have_http_status(:success)
    end

    it "returns 404 with an invalid slug" do
      get event_public_registration_path(event, reg: "bogus-slug")
      expect(response).to have_http_status(:not_found)
    end

    it "returns 404 with a slug from a different event" do
      other_event = create(:event)
      other_registration = create(:event_registration, event: other_event, registrant: user.person)

      get event_public_registration_path(event, reg: other_registration.slug)
      expect(response).to have_http_status(:not_found)
    end

    context "as a guest" do
      before { sign_out user }

      it "allows access with a valid slug" do
        get event_public_registration_path(event, reg: registration.slug)
        expect(response).to have_http_status(:success)
      end
    end
  end

  describe "POST /events/:event_id/registrations" do
    let(:event) { create(:event, cost_cents: 0) }

    context "when the event has ended" do
      let(:event) { create(:event, :published, :ended, cost_cents: 0) }

      it "does not register" do
        expect {
          post event_registrant_registration_path(event_id: event.id)
        }.not_to change(EventRegistration, :count)
        expect(response).to redirect_to(event_path(event))
      end
    end

    context "with credit card payment" do
      let(:event) { create(:event, cost_cents: 15_00) }
      let(:fake_session) { double(url: "https://checkout.stripe.com/test", id: "cs_test_123") }

      before do
        fake_processor = double(checkout: fake_session)
        allow_any_instance_of(Person).to receive(:set_payment_processor)
        allow_any_instance_of(Person).to receive(:payment_processor).and_return(fake_processor)
      end

      it "redirects to Stripe Checkout" do
        post event_registrant_registration_path(event_id: event.id)

        expect(response).to redirect_to("https://checkout.stripe.com/test")
        expect(response.status).to eq(303)
      end
    end

    context "when successful" do
      it "creates a registration and returns turbo stream" do
        expect {
          post event_registrant_registration_path(event_id: event.id),
            headers: turbo_headers
        }.to change(EventRegistration, :count).by(1)

        expect(response).to have_http_status(:ok)
        expect(response.media_type).to eq("text/vnd.turbo-stream.html")
        expect(flash.now[:notice]).to eq("You have successfully registered for this event.")
      end

      it "creates notification records" do
        expect {
          post event_registrant_registration_path(event_id: event.id),
            headers: turbo_headers
        }.to change(Notification, :count).by(2)

        expect(Notification.last(2).map(&:kind)).to match_array(
          %w[event_registration_confirmation event_registration_confirmation_fyi]
        )
      end
    end

    context "when the user has no linked person" do
      let(:user) { create(:user, first_name: "Jamie", last_name: "Rivera-Cole", email: "jamie@example.com") }

      it "links and registers an existing person with the same name and email" do
        existing = create(:person, user: nil, first_name: "Jamie", last_name: "Rivera-Cole", email: "jamie@example.com")

        expect {
          post event_registrant_registration_path(event_id: event.id), headers: turbo_headers
        }.not_to change(Person, :count)

        expect(response).to have_http_status(:ok)
        expect(user.reload.person).to eq(existing)
        expect(event.event_registrations.last.registrant).to eq(existing)
      end

      it "creates a person when none matches" do
        expect {
          post event_registrant_registration_path(event_id: event.id), headers: turbo_headers
        }.to change(Person, :count).by(1)

        expect(user.reload.person).to have_attributes(first_name: "Jamie", last_name: "Rivera-Cole")
      end
    end

    context "when a cancelled registration exists" do
      let!(:cancelled_registration) do
        create(:event_registration, event: event, registrant: user.person, status: "cancelled")
      end

      it "reactivates the existing registration instead of creating a new one" do
        expect {
          post event_registrant_registration_path(event_id: event.id),
            headers: turbo_headers
        }.not_to change(EventRegistration, :count)

        expect(cancelled_registration.reload.status).to eq("registered")
        expect(response).to have_http_status(:ok)
        expect(flash.now[:notice]).to eq("Your registration has been reactivated.")
      end

      it "creates notification records on reactivation" do
        expect {
          post event_registrant_registration_path(event_id: event.id),
            headers: turbo_headers
        }.to change(Notification, :count).by(2)

        expect(Notification.last(2).map(&:kind)).to match_array(
          %w[event_registration_confirmation event_registration_confirmation_fyi]
        )
      end

      it "reactivates via HTML format and redirects to ticket" do
        post event_registrant_registration_path(event_id: event.id)

        expect(cancelled_registration.reload.status).to eq("registered")
        expect(response).to redirect_to(registration_ticket_path(cancelled_registration.slug))
        expect(flash[:notice]).to eq("Your registration has been reactivated.")
      end
    end

    context "when creation fails" do
      before do
        allow_any_instance_of(EventRegistration)
          .to receive(:save)
          .and_return(false)
        allow_any_instance_of(EventRegistration)
          .to receive_message_chain(:errors, :full_messages)
          .and_return([ "Cannot register" ])
      end

      it "returns turbo stream with alert" do
        post event_registrant_registration_path(event_id: event.id),
          headers: turbo_headers

        expect(response).to have_http_status(:ok)
        expect(response.media_type).to eq("text/vnd.turbo-stream.html")
        expect(flash.now[:alert]).to eq("Cannot register")
      end
    end
  end
end
