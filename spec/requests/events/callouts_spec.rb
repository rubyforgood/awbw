require "rails_helper"

RSpec.describe "Events::Callouts", type: :request do
  let(:registration) { create(:event_registration, event: event) }

  # These pages are reachable by slug (no login), so the built-in callout's
  # published state is the only gate. A hidden (or not-yet-materialized) callout
  # redirects back to the ticket so a stray link can't surface it.
  let(:event) { create(:event) }

  describe "GET /registration/:slug/faq" do
    it "renders the FAQ as collapsible toggles from the row's hydrated default content when published" do
      BuiltinCallouts.seed(event)
      event.registration_ticket_callouts.find_by(builtin_key: "faq").update!(hidden: false)
      get registration_faq_path(registration.slug)
      expect(response).to have_http_status(:success)
      expect(response.body).to include("<details")
      expect(response.body).to include("Who is this training designed for?")
    end

    it "shows no content (no code fallback) once the FAQ description is blanked" do
      BuiltinCallouts.seed(event)
      event.registration_ticket_callouts.find_by(builtin_key: "faq").update!(description: "", hidden: false)
      get registration_faq_path(registration.slug)
      expect(response).to have_http_status(:success)
      # The default questions live on the row (hydrated), so blanking it shows
      # blank — the same as every other callout, not the code-defined default.
      expect(response.body).not_to include("Who is this training designed for?")
    end

    it "renders the editable FAQ callout copy when the card is materialized" do
      BuiltinCallouts.seed(event)
      faq = event.registration_ticket_callouts.find_by(builtin_key: "faq")
      faq.update!(description: "<details><summary>Custom question</summary><p>Custom answer</p></details>", hidden: false)

      get registration_faq_path(registration.slug)
      expect(response.body).to include("Custom question")
      expect(response.body).to include("Custom answer")
      expect(response.body).not_to include("Who is this training designed for?")
    end

    it "redirects to the ticket when the callout is hidden or absent" do
      get registration_faq_path(registration.slug)
      expect(response).to redirect_to(registration_ticket_path(registration.slug))
    end
  end

  # The intro copy an admin types into a built-in's materialized callout row (its
  # "Callout page text" / description) renders on that built-in's public page —
  # including its <details> dropdowns as styled toggles — the same way regardless
  # of which built-in it was entered into.
  describe "built-in page copy from the callout row description" do
    it "renders the CE callout's description on the CE page" do
      BuiltinCallouts.seed(event)
      event.registration_ticket_callouts.find_by(builtin_key: "ce_hours")
        .update!(description: "<p>Bring your license number.</p>", hidden: false)

      get registration_ce_path(registration.slug)

      expect(response).to have_http_status(:success)
      expect(response.body).to include("Bring your license number.")
    end

    it "renders the handouts callout's description (with dropdowns) on the handouts page" do
      create(:registration_ticket_callout, event:, builtin_key: "handouts", hidden: false,
             description: "<details><summary>What to bring</summary><p>Scissors and glue.</p></details>")

      get registration_handouts_path(registration.slug)

      expect(response).to have_http_status(:success)
      expect(response.body).to include("What to bring")
      expect(response.body).to include("Scissors and glue.")
      # Rendered through _rich_content, so the disclosure becomes a styled toggle.
      expect(response.body).to include("<details")
    end

    it "renders the scholarship callout's description on the scholarship page" do
      registration.update!(scholarship_requested: true)
      BuiltinCallouts.seed(event)
      event.registration_ticket_callouts.find_by(builtin_key: "scholarship")
        .update!(description: "<p>About your scholarship.</p>", hidden: false)

      get registration_scholarship_path(registration.slug)

      expect(response).to have_http_status(:success)
      expect(response.body).to include("About your scholarship.")
    end
  end

  # The per-registrant link a bulk email's "Open …" button points at.
  describe "GET /registration/:slug/callouts/:callout_id" do
    let(:resource) { create(:resource) }
    let(:callout) { create(:registration_ticket_callout, event:, resource:) }

    it "sends the registrant to their copy of the callout page" do
      get registration_callout_link_path(registration.slug, callout)

      expect(response).to redirect_to(event_registration_ticket_callout_path(event, callout, reg: registration.slug))
    end

    it "sends the registrant to one resource on the callout" do
      get registration_callout_link_path(registration.slug, callout, resource_id: resource.id)

      expect(response).to redirect_to(registration_resource_path(registration.slug, resource, return_to: "callout", callout_id: callout.id))
    end

    it "falls back to the ticket once the callout is unpublished" do
      callout.update!(hidden: true)

      get registration_callout_link_path(registration.slug, callout)

      expect(response).to redirect_to(registration_ticket_path(registration.slug))
    end

    it "falls back to the ticket for another event's callout" do
      get registration_callout_link_path(registration.slug, create(:registration_ticket_callout))

      expect(response).to redirect_to(registration_ticket_path(registration.slug))
    end
  end

  describe "GET /registration/:slug/handouts" do
    it "renders the handouts page when its callout is published" do
      create(:registration_ticket_callout, event:, builtin_key: "handouts", hidden: false)
      get registration_handouts_path(registration.slug)
      expect(response).to have_http_status(:success)
    end

    it "shows each linked resource card with its join-row subtitle" do
      callout = create(:registration_ticket_callout, event:, builtin_key: "handouts", hidden: false)
      resource = create(:resource, title: "Aha Moments")
      create(:registration_ticket_callout_resource, registration_ticket_callout: callout,
             resource:, subtitle: "Reflect on the workshop", page_content: "Long detail copy.")

      get registration_handouts_path(registration.slug)

      expect(response.body).to include("Reflect on the workshop")
      # Page content is detail-page only, never on the card.
      expect(response.body).not_to include("Long detail copy.")
    end

    it "redirects to the ticket when the callout is hidden" do
      create(:registration_ticket_callout, event:, builtin_key: "handouts", hidden: true)
      get registration_handouts_path(registration.slug)
      expect(response).to redirect_to(registration_ticket_path(registration.slug))
    end
  end

  describe "transfer banner across callout pages (#1944)" do
    let(:destination) { create(:event_registration, event: create(:event), registrant: registration.registrant) }

    before do
      registration.update!(status: "transferred_out")
      destination.update!(transferred_from_registration: registration)
    end

    it "shows the transfer banner and new-reg link on a page that had no explicit render (handouts)" do
      create(:registration_ticket_callout, event:, builtin_key: "handouts", hidden: false)

      get registration_handouts_path(registration.slug)

      expect(response.body).to include("You transferred out")
      expect(response.body).to include(registration_ticket_path(destination.slug))
    end

    it "sends the old payment page to the new registration's, which holds the balance" do
      create(:registration_ticket_callout, event:, builtin_key: "payment", hidden: false)

      get registration_payment_path(registration.slug)

      expect(response).to redirect_to(registration_payment_path(destination.slug))
    end

    it "keeps the old payment page while no destination is recorded" do
      create(:registration_ticket_callout, event:, builtin_key: "payment", hidden: false)
      destination.update!(transferred_from_registration: nil)

      get registration_payment_path(registration.slug)

      expect(response).to have_http_status(:success)
    end
  end

  describe "cancelled registration" do
    before do
      BuiltinCallouts.seed(event)
      event.registration_ticket_callouts.builtin.each { |callout| callout.update!(hidden: false) }
      registration.update!(status: "cancelled")
    end

    it "sends every callout page back to the ticket" do
      callout = create(:registration_ticket_callout, event:, hidden: false)
      [
        registration_faq_path(registration.slug),
        registration_payment_path(registration.slug),
        registration_handouts_path(registration.slug),
        registration_videoconference_path(registration.slug),
        registration_staff_path(registration.slug),
        registration_ce_path(registration.slug),
        registration_certificate_path(registration.slug),
        registration_callout_form_path(registration.slug, callout),
        registration_callout_link_path(registration.slug, callout)
      ].each do |path|
        get path
        expect(response).to redirect_to(registration_ticket_path(registration.slug)), path
        expect(flash[:alert]).to eq("This registration is cancelled."), path
      end
    end

    it "blocks callout actions" do
      post registration_ce_request_path(registration.slug)
      expect(response).to redirect_to(registration_ticket_path(registration.slug))
    end
  end

  describe "callout page header" do
    let(:event) { create(:event, title: "Windows workshop", start_date: Date.new(2020, 1, 12), end_date: Date.new(2099, 12, 12)) }

    it "shows the event title with the date range and daily times on the line below" do
      create(:registration_ticket_callout, event:, builtin_key: "staff", hidden: false)
      get registration_staff_path(registration.slug)
      expect(response.body).to include("Windows workshop")
      # "<Mon D, 2020> - <Mon D, 2099> · <times>" — the short_date_range format
      # (no weekday, with year); the exact day/time depend on the request time zone.
      expect(response.body).to match(/\w{3} \d{1,2}, 2020 - \w{3} \d{1,2}, 2099 · .+m [A-Z]{3}/)
    end
  end

  describe "GET /registration/:slug/staff" do
    it "renders the staff roster with the event's staff cards when published" do
      create(:registration_ticket_callout, event:, builtin_key: "staff", hidden: false,
             title: "Your event team")
      create(:event_staff, event:, person: create(:person, first_name: "Dana", last_name: "Facil"))

      get registration_staff_path(registration.slug)

      expect(response).to have_http_status(:success)
      expect(response.body).to include("Dana")
      expect(response.body).to include("Your event team")
    end

    it "renders the empty state when the event has no staff" do
      create(:registration_ticket_callout, event:, builtin_key: "staff", hidden: false)
      get registration_staff_path(registration.slug)
      expect(response).to have_http_status(:success)
      expect(response.body).to include("None yet!")
    end

    it "titles the page with the callout row's editable title" do
      create(:registration_ticket_callout, event:, builtin_key: "staff", hidden: false,
             title: "Meet our facilitators")
      get registration_staff_path(registration.slug)
      expect(response.body).to include("Meet our facilitators")
    end

    it "renders the callout row's editable intro copy above the roster" do
      create(:registration_ticket_callout, event:, builtin_key: "staff", hidden: false,
             description: "<p>Say hi to our team.</p>")
      get registration_staff_path(registration.slug)
      expect(response.body).to include("Say hi to our team.")
    end

    it "redirects to the ticket when the callout is hidden or absent" do
      create(:registration_ticket_callout, event:, builtin_key: "staff", hidden: true)
      get registration_staff_path(registration.slug)
      expect(response).to redirect_to(registration_ticket_path(registration.slug))
    end

    it "shows a staff member's primary age range, gated by their profile toggle" do
      age_type = create(:category_type, name: "AgeRange", published: true)
      youth = create(:category, :published, category_type: age_type, name: "Youth")
      staffer = create(:person)
      staffer.tag_age_groups(primary_ids: [ youth.id ], additional_ids: [])
      create(:registration_ticket_callout, event:, builtin_key: "staff", hidden: false)
      create(:event_staff, event:, person: staffer)

      get registration_staff_path(registration.slug)
      expect(response.body).to include("Youth")

      staffer.update!(profile_show_age_ranges: false)
      get registration_staff_path(registration.slug)
      expect(response.body).not_to include("Youth")
    end

    it "shows a staff member's license credentials, gated by their profile toggle" do
      staffer = create(:person)
      create(:professional_license, person: staffer, kind: "LMFT", number: "44556")
      create(:registration_ticket_callout, event:, builtin_key: "staff", hidden: false)
      create(:event_staff, event:, person: staffer)

      get registration_staff_path(registration.slug)
      expect(response.body).to include("LMFT")

      staffer.update!(profile_show_credentials: false)
      get registration_staff_path(registration.slug)
      expect(response.body).not_to include("LMFT")
    end

    it "shows an admin-only Edit staff button to admins" do
      create(:registration_ticket_callout, event:, builtin_key: "staff", hidden: false)
      sign_in create(:user, super_user: true)
      get registration_staff_path(registration.slug)
      expect(response.body).to include(edit_staff_event_path(event))
    end

    it "hides the Edit staff button from non-admin registrants" do
      create(:registration_ticket_callout, event:, builtin_key: "staff", hidden: false)
      get registration_staff_path(registration.slug)
      expect(response.body).not_to include(edit_staff_event_path(event))
    end
  end

  describe "GET /registration/:slug/payment" do
    let(:event) { create(:event, cost_cents: 10_000) }

    context "on a transferred-in registration" do
      let(:source_event) { create(:event, title: "Original training", cost_cents: 10_000) }
      let(:source) { create(:event_registration, event: source_event, registrant: registration.registrant, status: "transferred_out") }

      before do
        registration.update!(transferred_from_registration: source)
        create(:allocation, allocatable: source, amount: 4_000,
          source: create(:payment, person: source.registrant, amount_cents: 4_000, amount_cents_remaining: 4_000))
      end

      it "shows the original payment, the balance left, and a way to pay here" do
        get registration_payment_path(registration.slug)

        expect(response.body).to include("$40")
        expect(response.body).to include("Paid toward Original training")
        expect(response.body).to include("$60")
        expect(response.body).to include(registration_pay_path(registration.slug))
      end

      it "drops the pay action once its own payment clears the balance" do
        create(:allocation, allocatable: registration, amount: 6_000,
          source: create(:payment, person: source.registrant, amount_cents: 6_000, amount_cents_remaining: 6_000))

        get registration_payment_path(registration.slug)

        expect(response.body).not_to include(registration_pay_path(registration.slug))
        expect(response.body).to include("Available once your payment is received in full").or include("Paid-in-full receipt")
      end
    end

    it "shows the W-9 document's materialized join-row subtitle, not hard-coded copy" do
      callout = create(:registration_ticket_callout, event:, builtin_key: "payment")
      w9 = create(:resource, title: "W-9")
      create(:registration_ticket_callout_resource, registration_ticket_callout: callout,
             resource: w9, subtitle: "Custom W-9 line")

      get registration_payment_path(registration.slug)

      expect(response.body).to include("Custom W-9 line")
      expect(response.body).not_to include("AWBW's W-9 tax form for your records")
    end

    it "links the W-9 before any payment so payers can register AWBW as a vendor" do
      callout = create(:registration_ticket_callout, event:, builtin_key: "payment")
      w9 = create(:resource, title: "W-9")
      create(:registration_ticket_callout_resource, registration_ticket_callout: callout,
             resource: w9, subtitle: "AWBW's W-9 tax form for your records")

      get registration_payment_path(registration.slug)

      expect(response.body).to include("W-9 tax form for your records")
      expect(response.body).to include(registration_resource_path(registration.slug, w9, return_to: "payment"))
    end

    it "orders the documents invoice, then W-9, then receipt last" do
      callout = create(:registration_ticket_callout, event:, builtin_key: "payment")
      w9 = create(:resource, title: "W-9")
      create(:registration_ticket_callout_resource, registration_ticket_callout: callout,
             resource: w9, subtitle: "AWBW's W-9 tax form for your records")

      get registration_payment_path(registration.slug)

      expect(response.body.index("Itemized invoice for this registration"))
        .to be < response.body.index("W-9 tax form for your records")
      expect(response.body.index("W-9 tax form for your records"))
        .to be < response.body.index("Available once your payment is received in full")
    end

    it "keeps the W-9 dormant on a free event (linked, but no document renders)" do
      free_event = create(:event, cost_cents: 0)
      callout = create(:registration_ticket_callout, event: free_event, builtin_key: "payment")
      w9 = create(:resource, title: "W-9")
      create(:registration_ticket_callout_resource, registration_ticket_callout: callout,
             resource: w9, subtitle: "AWBW's W-9 tax form for your records")
      free_registration = create(:event_registration, event: free_event)

      get registration_payment_path(free_registration.slug)

      expect(response).to have_http_status(:success)
      # The link exists, but the payment surface only shows documents once the
      # event has a cost, so neither the W-9 nor the invoice renders.
      expect(response.body).not_to include("AWBW's W-9 tax form for your records")
      expect(response.body).not_to include("Itemized invoice for this registration")
    end

    it "shows the ticket payment deadline while a balance is due" do
      event.update!(payment_due_deadline: Time.zone.local(2026, 4, 9, 17, 0))

      get registration_payment_path(registration.slug)

      expect(response.body).to include("Due by")
      expect(response.body).to include("April 9, 2026")
    end

    it "omits the deadline once the balance is paid in full" do
      event.update!(payment_due_deadline: Time.zone.local(2026, 4, 9, 17, 0))
      payment = create(:payment, type: "CashPayment", amount_cents: event.cost_cents, amount_cents_remaining: nil)
      create(:allocation, source: payment, allocatable: registration, amount: event.cost_cents)

      get registration_payment_path(registration.slug)

      expect(response.body).not_to include("April 9, 2026")
    end
  end

  describe "GET /registration/:slug/ce" do
    let(:event) { create(:event, ce_hours_offered: 6) }

    it "links resources on the CE callout to their own page, returning to the CE page" do
      resource = create(:resource, title: "CE sign-in instructions")
      create(:registration_ticket_callout, event:, builtin_key: "ce_hours", title: "CE hours", resources: [ resource ])
      resource_path = registration_resource_path(registration.slug, resource, return_to: "ce_hours")

      get registration_ce_path(registration.slug)

      expect(response.body).to include(resource_path).and include("CE sign-in instructions")

      get resource_path

      expect(response.body).to include(registration_ce_path(registration.slug)).and include("Back to CE hours")
    end
  end

  describe "GET /registration/:slug/videoconference" do
    let(:event) { create(:event, videoconference_url: "https://example.com/zoom") }

    it "unlocks for a transferred-in registrant whose scholarship and payment span both registrations" do
      event.update!(cost_cents: 150_000)
      create(:registration_ticket_callout, event:, builtin_key: "videoconference", hidden: false)
      source = create(:event_registration, event: create(:event, cost_cents: 150_000),
        registrant: registration.registrant, status: "transferred_out")
      registration.update!(transferred_from_registration: source)
      create(:allocation, allocatable: source, amount: 50_000,
        source: create(:scholarship, recipient: source.registrant, amount_cents: 50_000))
      create(:allocation, allocatable: registration, amount: 100_000,
        source: create(:payment, person: source.registrant, amount_cents: 100_000, amount_cents_remaining: 100_000))

      get registration_videoconference_path(registration.slug)

      expect(response.body).to include("Join on")
      expect(response.body).not_to include("unlocks once both of these are met")
    end

    it "links resources on the built-in callout to their own page, not inline" do
      resource = create(:resource)
      create(:downloadable_asset, owner: resource)
      create(:registration_ticket_callout, event:, builtin_key: "videoconference",
        title: "Videoconference", resources: [ resource ])

      get registration_videoconference_path(registration.slug)

      expect(response).to have_http_status(:success)
      expect(response.body).to include(registration_resource_path(registration.slug, resource, return_to: "videoconference"))
      # The file itself is only shown on the resource's own page, not embedded here.
      expect(response.body).not_to include(rails_blob_path(resource.downloadable_asset.file, only_path: true))
    end

    it "lists both unlock conditions while the details aren't visible yet" do
      create(:registration_ticket_callout, event:, builtin_key: "videoconference",
        display_from: 23.days.from_now)

      get registration_videoconference_path(registration.slug)

      expect(response.body).to include("unlocks once both of these are met")
      expect(response.body).to include("Your payment is on file")
      expect(response.body).not_to include("https://example.com/zoom")

      # The checklist and the calendar hover surface the same unlock date (read
      # from the body to stay independent of the request's time zone).
      reveal_date = response.body[/Available from ([A-Z][a-z]+ \d{1,2}, \d{4})/, 1]
      expect(reveal_date).to be_present
      # "isn't" is HTML-escaped on the page (isn&#39;t), so match the apostrophe-free part.
      expect(response.body).to include("in this calendar entry yet")
      expect(response.body).to include("Re-download it from the Portal")
      expect(response.body).to include("on #{reveal_date}")
    end
  end

  # The single-resource page is where a document is actually shown: the inline
  # preview and download button live here, not on the callout list pages that
  # link to it.
  describe "GET /registration/:slug/resource/:resource_id" do
    let(:event) { create(:event) }

    context "with a PDF resource" do
      let(:resource) { create(:resource) }

      before { create(:downloadable_asset, owner: resource) }

      it "shows the PDF inline preview and a download button" do
        get registration_resource_path(registration.slug, resource)

        expect(response).to have_http_status(:success)
        expect(response.body).to include("type=\"application/pdf\"")
        # Streamed same-origin via proxy mode so object-src :self covers it.
        expect(response.body).to include(rails_storage_proxy_path(resource.downloadable_asset.file, disposition: :inline))
        expect(response.body).to include("fa-download")
      end

      it "relaxes object-src to :self for the PDF <object> preview" do
        get registration_resource_path(registration.slug, resource)

        expect(response.headers["Content-Security-Policy-Report-Only"]).to include("object-src 'self'")
      end
    end

    context "with a non-PDF resource" do
      let(:resource) { create(:resource) }

      before { create(:downloadable_asset, :with_image, owner: resource) }

      it "renders the preview instead of an inline PDF viewer" do
        get registration_resource_path(registration.slug, resource)

        expect(response).to have_http_status(:success)
        expect(response.body).not_to include("type=\"application/pdf\"")
      end
    end

    context "admin edit button" do
      let(:resource) { create(:resource) }

      it "shows an admin-only Edit link to change the PDF when signed in as an admin" do
        sign_in create(:user, super_user: true)

        get registration_resource_path(registration.slug, resource)

        expect(response.body).to include(edit_resource_path(resource))
      end

      it "hides the Edit link from registrants viewing the page" do
        get registration_resource_path(registration.slug, resource)

        expect(response.body).not_to include(edit_resource_path(resource))
      end
    end

    context "page content" do
      let(:resource) { create(:resource) }

      it "shows the join row's page content below the title" do
        callout = create(:registration_ticket_callout, event:, builtin_key: "handouts")
        create(:registration_ticket_callout_resource, registration_ticket_callout: callout,
               resource:, subtitle: "Short card line", page_content: "The longer page content copy.")

        get registration_resource_path(registration.slug, resource, return_to: "handouts")

        expect(response.body).to include("The longer page content copy.")
        # The subtitle is a card-only line, not shown on the resource page.
        expect(response.body).not_to include("Short card line")
      end

      it "shows no page content when the resource isn't linked to the origin callout" do
        create(:registration_ticket_callout, :builtin, event:, builtin_key: "handouts")

        get registration_resource_path(registration.slug, resource, return_to: "handouts")

        expect(response).to have_http_status(:success)
      end
    end

    context "eyebrow" do
      let(:resource) { create(:resource) }

      it "returns to the built-in callout it came from" do
        get registration_resource_path(registration.slug, resource, return_to: "videoconference")

        expect(response.body).to include(registration_videoconference_path(registration.slug))
      end

      it "returns to the custom callout it came from" do
        callout = create(:registration_ticket_callout, event:, title: "Parking")

        get registration_resource_path(registration.slug, resource, return_to: "callout", callout_id: callout.id)

        expect(response.body).to include(event_registration_ticket_callout_path(event, callout, reg: registration.slug))
        expect(response.body).to include("Back to Parking")
      end

      it "falls back to the ticket when reached directly" do
        get registration_resource_path(registration.slug, resource)

        expect(response.body).to include(registration_ticket_path(registration.slug))
        expect(response.body).to include("Back to ticket")
      end
    end
  end

  describe "GET /registration/:slug/ce" do
    context "when CE is registered" do
      let(:event) { create(:event) }

      before do
        license = create(:professional_license, person: registration.registrant, number: nil)
        create(:continuing_education_registration, event_registration: registration, professional_license: license)
      end

      it "renders the CE page" do
        get registration_ce_path(registration.slug)
        expect(response).to have_http_status(:success)
      end

      context "with checkout=success" do
        it "shows a success flash" do
          get registration_ce_path(registration.slug, checkout: "success")
          expect(flash[:notice]).to eq("Your CE payment was successful.")
        end
      end

      context "with checkout=cancelled" do
        it "shows a cancelled flash" do
          get registration_ce_path(registration.slug, checkout: "cancelled")
          expect(flash[:alert]).to eq("CE payment was cancelled. You can try again whenever you're ready.")
        end
      end
    end

    context "when CE is not registered" do
      let(:event) { create(:event, ce_hours_offered: 6) }

      it "renders the opt-in form inside the flip frame" do
        get registration_ce_path(registration.slug)
        expect(response).to have_http_status(:success)
        button = Nokogiri::HTML(response.body).at_css("turbo-frame#ce_request_section input[value='Request CE credit']")
        expect(button).to be_present
      end

      it "flips the frame to the license section once CE is requested" do
        post registration_ce_request_path(registration.slug)

        # Turbo re-fetches the redirect target for the frame; the same frame now
        # carries the license-entry section instead of the opt-in button.
        get registration_ce_path(registration.slug), headers: { "Turbo-Frame" => "ce_request_section" }
        frame = Nokogiri::HTML(response.body).at_css("turbo-frame#ce_request_section")
        expect(frame.text).to include("Your CE credit")
        expect(frame.text).not_to include("Request CE credit")
      end
    end

    context "when the event has a CE fee" do
      let(:event) do
        create(:event, ce_hours_offered: 6, ce_hours_cost_cents: 15_000,
               ce_payment_due_deadline: Time.zone.local(2026, 7, 22, 9, 0))
      end

      it "states the concrete fee on the opt-in page before registering" do
        get registration_ce_path(registration.slug)
        expect(response.body).to include("CE hours are available for $150.")
      end

      it "links a locked license's 'Contact us' out of the Turbo frame to the contact page" do
        license = create(:professional_license, person: registration.registrant, number: "LIC-7")
        create(:continuing_education_registration, event_registration: registration,
               professional_license: license, certificate_sent_at: Time.current)

        get registration_ce_path(registration.slug)
        link = Nokogiri::HTML(response.body).at_css("turbo-frame#license_section a[href='#{contact_us_path}']")
        expect(link).to be_present
        expect(link["data-turbo-frame"]).to eq("_top")
      end

      context "once CE is registered with a balance due" do
        before do
          license = create(:professional_license, person: registration.registrant, number: "LIC-9")
          create(:continuing_education_registration, event_registration: registration,
                 professional_license: license, cost_cents: 15_000)
        end

        it "surfaces the payment-due deadline as a stat" do
          get registration_ce_path(registration.slug)
          expect(response.body).to include("Payment due")
          expect(response.body).to include("on July 22, 2026")
        end

        it "omits the payment-due deadline once paid in full" do
          ce = registration.continuing_education_registrations.first
          payment = create(:payment, person: registration.registrant, amount_cents: 15_000, amount_cents_remaining: nil)
          create(:allocation, source: payment, allocatable: ce, amount: 15_000)

          get registration_ce_path(registration.slug)
          expect(response.body).not_to include("on July 22, 2026")
        end
      end
    end
  end

  describe "POST /registration/:slug/ce/pay" do
    let(:event) { create(:event, ce_hours_offered: 6, ce_hours_cost_cents: 15_000) }
    let(:fake_session) { double(url: "https://checkout.stripe.com/test", id: "cs_test_123") }

    before do
      license = create(:professional_license, person: registration.registrant, number: "LIC-1")
      create(:continuing_education_registration, event_registration: registration,
             professional_license: license, cost_cents: 15_000)

      fake_processor = double(checkout: fake_session)
      allow_any_instance_of(Person).to receive(:set_payment_processor)
      allow_any_instance_of(Person).to receive(:payment_processor).and_return(fake_processor)
    end

    it "redirects to Stripe Checkout when a CE balance is due" do
      post registration_ce_pay_path(registration.slug)
      expect(response).to redirect_to("https://checkout.stripe.com/test")
      expect(response.status).to eq(303)
    end

    it "includes ce_registration_id and event_registration_id in the checkout metadata" do
      captured = nil
      fake_processor = double
      allow(fake_processor).to receive(:checkout) { |params| captured = params; fake_session }
      allow_any_instance_of(Person).to receive(:set_payment_processor)
      allow_any_instance_of(Person).to receive(:payment_processor).and_return(fake_processor)

      post registration_ce_pay_path(registration.slug)

      expect(captured[:metadata]).to include(
        ce_registration_id: registration.continuing_education_registrations.first.id,
        event_registration_id: registration.id
      )
    end

    it "updates the checkout_session_id on the registration" do
      post registration_ce_pay_path(registration.slug)
      expect(registration.reload.checkout_session_id).to eq("cs_test_123")
    end

    context "when no CE registration exists" do
      before { registration.continuing_education_registrations.destroy_all }

      it "redirects with an alert" do
        post registration_ce_pay_path(registration.slug)
        expect(response).to redirect_to(registration_ce_path(registration.slug))
        expect(flash[:alert]).to eq("No CE payment is due.")
      end
    end

    context "when the CE balance is zero" do
      before do
        registration.continuing_education_registrations.first.update!(cost_cents: 0)
      end

      it "redirects with an alert" do
        post registration_ce_pay_path(registration.slug)
        expect(response).to redirect_to(registration_ce_path(registration.slug))
        expect(flash[:alert]).to eq("No CE payment is due.")
      end
    end
  end

  # Shared setup for the scholarship callout page and its agree action.
  context "scholarship agreement" do
    let(:event)        { create(:event, cost_cents: 10_000) }
    let(:registration) { create(:event_registration, event: event, scholarship_requested: true) }
    let(:scholarship)  { create(:scholarship, recipient: registration.registrant, amount_cents: 5_000) }
    let!(:allocation)  { create(:allocation, source: scholarship, allocatable: registration, amount: 5_000) }

    describe "a recipients survey with scholarship tasks still outstanding" do
      let(:survey) { create(:form, name: "Recipients survey", role: "recipient_survey") }
      let!(:survey_field) { create(:form_field, form: survey, name: "What did you take away?") }
      let(:scholarship_callout) { create(:registration_ticket_callout, event:, builtin_key: "scholarship") }

      before do
        scholarship.update!(agreement_signed: true, tasks_completed: false)
        scholarship_callout.update!(hidden: false)
        scholarship_callout.registration_ticket_callout_forms.create!(form: survey, display_from: 1.day.ago)
      end

      it "opens the survey in its expanded form card once the agreement is signed" do
        get registration_scholarship_path(registration.slug)

        expect(response.body).to include("callout_form[form_fields][#{survey_field.id}]")
        expect(response.body).to match(/<details id="form-#{survey.id}" class="group\/collapsible-card[^"]*"\s+open>/)
      end

      it "accepts the submission" do
        post registration_callout_form_submit_path(registration.slug, scholarship_callout, survey),
          params: { callout_form: { form_fields: { survey_field.id.to_s => "So much" } } }

        expect(registration.reload.post_survey_completed?).to be(true)
      end
    end

    describe "an anonymous recipients survey on the scholarship page" do
      let(:survey) { create(:form, name: "Recipients survey", role: "recipient_survey", anonymous: true) }
      let!(:survey_field) { create(:form_field, form: survey, name: "What did you take away?") }
      let(:scholarship_callout) { create(:registration_ticket_callout, event:, builtin_key: "scholarship") }

      before do
        scholarship.update!(agreement_signed: true, tasks_completed: true)
        scholarship_callout.update!(hidden: false)
        scholarship_callout.registration_ticket_callout_forms.create!(form: survey, display_from: 1.day.ago)
      end

      it "records the answers anonymously and shows the survey as completed without the answers" do
        post registration_callout_form_submit_path(registration.slug, scholarship_callout, survey),
          params: { callout_form: { form_fields: { survey_field.id.to_s => "So much" } } }

        expect(FormSubmission.last.person).to be_nil
        expect(registration.reload.post_survey_completed?).to be(true)

        get registration_scholarship_path(registration.slug)

        expect(response.body).to include("submitted anonymously")
        expect(response.body).not_to include("So much")
        expect(response.body).not_to include("callout_form[form_fields][#{survey_field.id}]")
      end
    end

    describe "GET /registration/:slug/scholarship" do
      it "shows the amount as offered with an Agree button while unsigned" do
        get registration_scholarship_path(registration.slug)

        expect(response).to have_http_status(:success)
        expect(response.body).to include("Amount offered")
        expect(response.body).to include("Offered")
        expect(response.body).to match(/name="agreement" value="yes"/)
      end

      it "shows the award as signed with the date once the agreement is signed" do
        scholarship.update!(agreement_signed: true)
        get registration_scholarship_path(registration.slug)

        expect(response.body).to include("Amount awarded")
        expect(response.body).to include("Agreement accepted")
        expect(response.body).to include("Tasks outstanding")
      end

      it "frames the balance as the accept/decline choice while unsigned" do
        get registration_scholarship_path(registration.slug)

        # $100 event cost − $50 scholarship allocation = $50 owed if accepted,
        # the full $100 if declined.
        expect(response.body).to include("Accept and you'll owe")
        expect(response.body).to include("$50")
        expect(response.body).to match(/Decline and\s*<strong>\$100<\/strong> is due/)
      end

      it "states the balance plainly once the agreement is signed" do
        scholarship.update!(agreement_signed: true)
        get registration_scholarship_path(registration.slug)

        expect(response.body).to match(/You'll owe\s*<strong>\$50<\/strong>/)
        expect(response.body).not_to include("Accept and you'll owe")
        expect(response.body).not_to include("Decline and")
      end

      it "prices the decline off this award alone, not the whole registration" do
        create(:allocation, source: create(:payment, amount_cents: 5_000, amount_cents_remaining: 5_000),
                            allocatable: registration, amount: 5_000)
        get registration_scholarship_path(registration.slug)

        # The $50 already paid stays paid, so declining leaves $50 due, not $100.
        expect(response.body).to include("registration is fully covered")
        expect(response.body).to match(/Decline and\s*<strong>\$50<\/strong> is due/)
      end

      it "offers a Decline option with a reason box while unsigned" do
        get registration_scholarship_path(registration.slug)

        expect(response.body).to include("Decline")
        expect(response.body).to match(/name="decline_reason"/)
      end

      it "shows the declined state instead of the buttons once declined" do
        scholarship.decline_agreement!("Timing no longer works")
        get registration_scholarship_path(registration.slug)

        expect(response.body).to include("You declined this scholarship")
        expect(response.body).not_to match(/name="agreement" value="yes"/)
      end

      it "re-offers all three options once the admin changes the amount after a support request" do
        scholarship.request_additional_support!(contribution_cents: 2_000)
        get registration_scholarship_path(registration.slug)
        expect(response.body).to include("You requested additional support")
        expect(response.body).not_to match(/name="agreement" value="yes"/)

        scholarship.update!(amount_cents: 7_000)
        get registration_scholarship_path(registration.slug)

        expect(response.body).to match(/name="agreement" value="yes"/)
        expect(response.body).to match(/name="contribution_amount"/)
        expect(response.body).to match(/name="decline_reason"/)
      end

      it "hides the agreement history from a registrant (public view)" do
        scholarship.decline_agreement!("Timing no longer works")
        get registration_scholarship_path(registration.slug)

        expect(response.body).not_to include("Agreement history")
      end

      context "when an admin is viewing" do
        let(:admin) { create(:user, :with_person, super_user: true) }
        before { sign_in admin }

        it "shows the admin-only agreement history once there are responses" do
          scholarship.decline_agreement!("Timing no longer works")
          get registration_scholarship_path(registration.slug)

          expect(response.body).to include("Agreement history")
          expect(response.body).to include("Admin only")
        end
      end
    end

    context "on a transferred-in ticket with the award on the original registration" do
      let(:new_event) { create(:event) }
      let(:incoming) do
        create(:event_registration, event: new_event, registrant: registration.registrant,
          transferred_from_registration: registration)
      end

      before { registration.update!(status: "transferred_out") }

      it "records Agree on the award and emails the team and recipient" do
        expect {
          post registration_scholarship_agreement_path(incoming.slug), params: { agreement: "yes" }
        }.to have_enqueued_mail(ScholarshipMailer, :accepted_fyi)
          .and have_enqueued_mail(ScholarshipMailer, :accepted_confirmation)

        expect(response).to redirect_to(registration_scholarship_path(incoming.slug))
        expect(scholarship.reload.agreement_signed?).to be(true)
      end

      it "records Decline on the award and releases its allocation" do
        expect {
          post registration_scholarship_decline_path(incoming.slug), params: { decline_reason: "Timing no longer works" }
        }.to have_enqueued_mail(ScholarshipMailer, :declined_fyi)

        expect(response).to redirect_to(registration_scholarship_path(incoming.slug))
        expect(scholarship.reload.agreement_declined?).to be(true)
        expect(allocation.reload.amount).to eq(0)
      end

      it "records a support request on the award" do
        expect {
          post registration_scholarship_request_support_path(incoming.slug), params: { contribution_amount: "50" }
        }.to have_enqueued_mail(ScholarshipMailer, :additional_support_requested_fyi)

        expect(response).to redirect_to(registration_scholarship_path(incoming.slug))
        expect(scholarship.reload.agreement_support_requested?).to be(true)
      end

      context "with another award added on the new registration" do
        let!(:top_up) do
          create(:scholarship, recipient: incoming.registrant, amount_cents: 2_000).tap do |award|
            create(:allocation, source: award, allocatable: incoming, amount: 2_000)
          end
        end

        it "shows both awards on the ticket, each with its own agreement" do
          get registration_scholarship_path(incoming.slug)

          expect(response.body).to include("$50", "$20")
          expect(response.body.scan(/name="agreement" value="yes"/).size).to eq(2)
          expect(response.body).to include(%(name="scholarship_id" value="#{top_up.id}"))
        end

        it "sums the awards in a banner above them" do
          get registration_scholarship_path(incoming.slug)

          banner = Nokogiri::HTML(response.body).at_css("#scholarship-total")
          expect(banner.text.squish).to include("2 scholarships", "$70 total")
        end

        it "leaves a declined award out of the banner's total" do
          top_up.reload.decline_agreement!("Timing no longer works")

          get registration_scholarship_path(incoming.slug)

          banner = Nokogiri::HTML(response.body).at_css("#scholarship-total")
          expect(banner.text.squish).to include("1 scholarship", "$50 total", "1 declined award")
        end

        it "records Agree on the award the recipient chose" do
          post registration_scholarship_agreement_path(incoming.slug), params: { agreement: "yes", scholarship_id: top_up.id }

          expect(top_up.reload.agreement_signed?).to be(true)
          expect(scholarship.reload.agreement_signed?).to be(false)
        end

        it "ignores an award that isn't on this ticket" do
          stranger = create(:scholarship, recipient: create(:event_registration, event: event).registrant)

          post registration_scholarship_agreement_path(incoming.slug), params: { agreement: "yes", scholarship_id: stranger.id }

          expect(stranger.reload.agreement_signed?).to be(false)
        end
      end

      describe "the recipients survey" do
        let(:survey) { create(:form, name: "Recipients survey", role: "recipient_survey") }
        let!(:survey_field) { create(:form_field, form: survey, name: "What did you take away?") }
        let(:scholarship_callout) { create(:registration_ticket_callout, event: new_event, builtin_key: "scholarship") }

        before do
          scholarship_callout.update!(hidden: false)
          scholarship_callout.registration_ticket_callout_forms.create!(form: survey, display_from: 1.day.ago)
        end

        it "stays closed until the agreement is signed" do
          get registration_scholarship_path(incoming.slug)

          expect(response.body).not_to include("callout_form[form_fields][#{survey_field.id}]")
        end

        it "opens and accepts a submission once the agreement is signed" do
          post registration_scholarship_agreement_path(incoming.slug), params: { agreement: "yes" }

          get registration_scholarship_path(incoming.slug)
          expect(response.body).to include("callout_form[form_fields][#{survey_field.id}]")

          post registration_callout_form_submit_path(incoming.slug, scholarship_callout, survey),
            params: { callout_form: { form_fields: { survey_field.id.to_s => "So much" } } }
          expect(incoming.reload.post_survey_completed?).to be(true)
        end
      end
    end

    describe "the scholarship application" do
      let(:registration) { create(:event_registration, event:) }
      let(:form) { create(:form, name: "Scholarship application", role: "scholarship") }
      let!(:question) { create(:form_field, form:, name: "Why do you need this?", required: true) }

      before { create(:event_form, event:, form:, role: "scholarship") }

      it "prompts for a missing application, then accepts and stops prompting for it" do
        get registration_scholarship_path(registration.slug)
        expect(response.body).to include("Complete your scholarship application")

        get registration_scholarship_application_path(registration.slug)
        expect(response).to have_http_status(:success)
        expect(response.body).to include("callout_form[form_fields][#{question.id}]")

        expect {
          post registration_scholarship_application_path(registration.slug),
            params: { callout_form: { form_fields: { question.id.to_s => "I need help" } } }
        }.to change { FormSubmission.where(person: registration.registrant, event:, role: "scholarship").count }.by(1)

        expect(response).to redirect_to(registration_scholarship_path(registration.slug))
        expect(registration.reload.scholarship_requested?).to be(true)

        get registration_scholarship_path(registration.slug)
        expect(response.body).not_to include("Complete your scholarship application")
      end

      it "edits the existing submission instead of duplicating it" do
        post registration_scholarship_application_path(registration.slug),
          params: { callout_form: { form_fields: { question.id.to_s => "First answer" } } }
        submission = FormSubmission.find_by!(person: registration.registrant, event:, form:)

        expect {
          post registration_scholarship_application_path(registration.slug),
            params: { callout_form: { form_fields: { question.id.to_s => "Updated answer" } } }
        }.not_to change { FormSubmission.where(person: registration.registrant, event:, form:).count }

        expect(submission.reload.form_answers.find_by(form_field: question).submitted_answer).to eq("Updated answer")
      end
    end

    describe "POST /registration/:slug/scholarship/agreement" do
      it "signs the agreement and stamps the time when Agree is submitted" do
        expect(scholarship.agreement_signed?).to be(false)

        post registration_scholarship_agreement_path(registration.slug), params: { agreement: "yes" }

        expect(response).to redirect_to(registration_scholarship_path(registration.slug))
        expect(scholarship.reload.agreement_signed?).to be(true)
        expect(scholarship.latest_agreement_response.responded_at).to be_present
      end

      it "does not sign the agreement without an affirmative submission" do
        post registration_scholarship_agreement_path(registration.slug), params: { agreement: "" }

        expect(response).to redirect_to(registration_scholarship_path(registration.slug))
        expect(scholarship.reload.agreement_signed?).to be(false)
      end

      it "emails the trainings team and the recipient on a fresh acceptance, but not on a repeat" do
        expect {
          post registration_scholarship_agreement_path(registration.slug), params: { agreement: "yes" }
        }.to have_enqueued_mail(ScholarshipMailer, :accepted_fyi)
          .and have_enqueued_mail(ScholarshipMailer, :accepted_confirmation)

        expect {
          post registration_scholarship_agreement_path(registration.slug), params: { agreement: "yes" }
        }.not_to have_enqueued_mail(ScholarshipMailer, :accepted_confirmation)
      end

      it "redirects to the scholarship page when there is no awarded scholarship" do
        other = create(:event_registration, event: event, scholarship_requested: true)

        post registration_scholarship_agreement_path(other.slug), params: { agreement: "yes" }

        expect(response).to redirect_to(registration_scholarship_path(other.slug))
      end
    end

    describe "POST /registration/:slug/scholarship/decline" do
      it "records the decline with the reason and clears any signed state" do
        scholarship.update!(agreement_signed: true)

        post registration_scholarship_decline_path(registration.slug), params: { decline_reason: "Timing no longer works" }

        expect(response).to redirect_to(registration_scholarship_path(registration.slug))
        scholarship.reload
        expect(scholarship.agreement_declined?).to be(true)
        expect(scholarship.latest_agreement_response.reason).to eq("Timing no longer works")
        expect(scholarship.agreement_signed?).to be(false)
      end

      it "emails the trainings team about the decline" do
        expect {
          post registration_scholarship_decline_path(registration.slug), params: { decline_reason: "No longer available" }
        }.to have_enqueued_mail(ScholarshipMailer, :declined_fyi)
      end

      it "zeroes the scholarship allocation so it stops counting toward the balance" do
        expect(registration.reload.remaining_cost).to eq(5_000)

        post registration_scholarship_decline_path(registration.slug), params: { decline_reason: "No thanks" }

        expect(allocation.reload.amount).to eq(0)
        expect(registration.reload.remaining_cost).to eq(10_000)
      end

      it "is a no-op when already declined (no duplicate response row)" do
        scholarship.decline_agreement!("first")

        expect {
          post registration_scholarship_decline_path(registration.slug), params: { decline_reason: "second" }
        }.not_to change { scholarship.agreement_responses.count }

        expect(response).to redirect_to(registration_scholarship_path(registration.slug))
      end

      it "redirects to the scholarship page when there is no awarded scholarship" do
        other = create(:event_registration, event: event, scholarship_requested: true)

        post registration_scholarship_decline_path(other.slug), params: { decline_reason: "n/a" }

        expect(response).to redirect_to(registration_scholarship_path(other.slug))
      end
    end

    describe "POST /registration/:slug/scholarship/request-support" do
      it "records the request with the contribution amount and note" do
        post registration_scholarship_request_support_path(registration.slug),
          params: { contribution_amount: "$1,200.50", support_reason: "Employer can chip in" }

        expect(response).to redirect_to(registration_scholarship_path(registration.slug))
        scholarship.reload
        expect(scholarship.agreement_support_requested?).to be(true)
        response_row = scholarship.latest_agreement_response
        expect(response_row.contribution_cents).to eq(120_050)
        expect(response_row.reason).to eq("Employer can chip in")
      end

      it "leaves the award live so it keeps covering the balance (not a decline)" do
        expect(registration.reload.remaining_cost).to eq(5_000)

        post registration_scholarship_request_support_path(registration.slug), params: { contribution_amount: "50" }

        expect(scholarship.reload.agreement_declined?).to be(false)
        expect(allocation.reload.amount).to eq(5_000)
        expect(registration.reload.remaining_cost).to eq(5_000)
      end

      it "emails the trainings team" do
        expect {
          post registration_scholarship_request_support_path(registration.slug), params: { contribution_amount: "50" }
        }.to have_enqueued_mail(ScholarshipMailer, :additional_support_requested_fyi)
      end

      it "rejects a blank amount without recording a request" do
        expect {
          post registration_scholarship_request_support_path(registration.slug), params: { contribution_amount: "" }
        }.not_to change { scholarship.reload.agreement_response_status }

        expect(response).to redirect_to(registration_scholarship_path(registration.slug))
        expect(flash[:alert]).to be_present
      end

      it "redirects to the scholarship page when there is no awarded scholarship" do
        other = create(:event_registration, event: event, scholarship_requested: true)

        post registration_scholarship_request_support_path(other.slug), params: { contribution_amount: "50" }

        expect(response).to redirect_to(registration_scholarship_path(other.slug))
      end
    end
  end

  describe "GET /registration/:slug/certificate" do
    let(:event) { create(:event, :ended) }
    let(:registration) { create(:event_registration, event: event, status: "attended") }

    it "renders the certificate once it is unlocked" do
      get registration_certificate_path(registration.slug)
      expect(response).to have_http_status(:success)
      expect(response.body).to include("This certifies that")
    end

    it "shows the pending unlock conditions when the certificate isn't unlocked yet" do
      registration.update!(status: "registered")

      get registration_certificate_path(registration.slug)

      expect(response).to have_http_status(:success)
      expect(response.body).to include("unlocks once these are met")
      expect(response.body).to include("Your attendance is confirmed")
      expect(response.body).not_to include("This certifies that")
    end

    it "waits on a transferred-in recipient's tasks and lists them among the unlock conditions" do
      source = create(:event_registration, registrant: registration.registrant, status: "transferred_out")
      registration.update!(transferred_from_registration: source)
      scholarship = create(:scholarship, recipient: source.registrant, tasks_completed: false)
      create(:allocation, source: scholarship, allocatable: source, amount: 1_000)

      get registration_certificate_path(registration.slug)

      expect(response.body).to include("Your scholarship tasks are complete")
      expect(response.body).not_to include("This certifies that")
    end

    # An obligation on the registrant, not an unlock condition — so it sits below
    # the checklist rather than in it, where a tick would imply it was already met.
    it "states the completion deadline on the pending page when the event has one" do
      registration.update!(status: "registered")
      event.update!(completion_deadline: Date.new(2026, 8, 30))

      get registration_certificate_path(registration.slug)

      expect(response.body).to include("Complete this training by")
      expect(response.body).to include("August 30, 2026")
    end

    it "says nothing about a deadline on the pending page when the event has none" do
      registration.update!(status: "registered")

      get registration_certificate_path(registration.slug)

      expect(response.body).not_to include("Complete this training by")
    end

    it "shows a certificate chooser listing the completion and CE certificates when CE applies" do
      event.update!(ce_hours_offered: 6)
      license = create(:professional_license, person: registration.registrant, number: "LIC-1")
      ce = registration.continuing_education_registrations.create!(professional_license: license, hours: 6, cost_cents: 0)

      get registration_certificate_path(registration.slug)

      expect(response).to have_http_status(:success)
      expect(response.body).to include("Certificate of completion")
      expect(response.body).to include("CE confirmation of attendance")
      expect(response.body).to include(registration_ce_certificate_path(registration.slug, ce, return_to: "certificate"))
      # The chooser isn't the certificate document itself, and no clause lives here.
      expect(response.body).not_to include("This certifies that")
      expect(response.body).not_to include("Continuing Education Provider #")
    end

    it "unlocks the completion certificate when the CE credit was issued even without tracked attendance" do
      registration.update!(status: "registered")
      event.update!(ce_hours_offered: 6, end_date: 2.days.from_now)
      license = create(:professional_license, person: registration.registrant, number: "LIC-3")
      ce = registration.continuing_education_registrations.create!(professional_license: license, hours: 6)
      ce.mark_certificate_sent!

      get registration_certificate_path(registration.slug, document: "completion")

      expect(response.body).to include("This certifies that")
    end

    it "lists the CE certificate in the chooser once it's paid, whether or not the credit is earned yet" do
      registration.update!(status: "registered")
      event.update!(ce_hours_offered: 6)
      license = create(:professional_license, person: registration.registrant, number: "LIC-4")
      registration.continuing_education_registrations.create!(professional_license: license, hours: 6, cost_cents: 0)

      get registration_certificate_path(registration.slug)

      expect(response.body).to include("Certificate of completion")
      expect(response.body).to include("CE confirmation of attendance")
    end

    it "opens the completion certificate directly when CE is requested but not yet paid" do
      event.update!(ce_hours_offered: 6, ce_hours_cost_cents: 12_000)
      license = create(:professional_license, person: registration.registrant, number: "LIC-5")
      registration.continuing_education_registrations.create!(professional_license: license, hours: 6)

      get registration_certificate_path(registration.slug)

      expect(response.body).to include("This certifies that")
      expect(response.body).not_to include("CE confirmation of attendance")
    end

    it "opens the completion certificate directly when no CE credit was requested" do
      get registration_certificate_path(registration.slug)

      expect(response.body).to include("This certifies that")
      expect(response.body).not_to include("CE confirmation of attendance")
      expect(response.body).not_to include("Continuing Education Provider #")
    end

    context "for a facilitator training event" do
      let(:event) { create(:event, :ended, facilitator_training: true) }

      it "renders the branded training certificate instead of the completion one" do
        get registration_certificate_path(registration.slug)

        expect(response).to have_http_status(:success)
        expect(response.body).to include("Certificate of Training")
        expect(response.body).to include("AWBW Facilitator Certification Training")
        expect(response.body).to include("presented to")
        expect(response.body).to include(registration.registrant.full_name)
        expect(response.body).to include("certificate-training-border")
        # The default completion certificate's copy must not appear.
        expect(response.body).not_to include("This certifies that")
      end

      it "omits the signatures (no error) when the admin-managed record isn't present" do
        get registration_certificate_path(registration.slug)

        expect(response).to have_http_status(:success)
        expect(response.body).not_to include("Signed by Christy Turek Rials")
        expect(response.body).not_to include("/rails/active_storage")
      end

      it "renders the uploaded signature strip as a normalized web image when the record exists" do
        resource = create(:resource, role: "training_signatures", hidden_from_search: true)
        create(:primary_asset, :with_file, owner: resource)

        get registration_certificate_path(registration.slug)

        expect(response.body).to include("Signed by Christy Turek Rials")
        # The :card webp variant representation (format-normalized), not the raw
        # blob, so an upload a browser can't render in an <img> (e.g. a HEIC
        # phone photo) still displays.
        expect(response.body).to include("/rails/active_storage/representations/")
        expect(response.body).not_to include("/rails/active_storage/blobs/")
      end

      it "prefers a resource linked to the certificate callout over the role default" do
        # The role default carries no image, so a role-only lookup renders nothing.
        create(:resource, role: "training_signatures")
        connected = create(:resource, title: "Event-specific signatures", hidden_from_search: true)
        create(:primary_asset, :with_file, owner: connected)
        create(:registration_ticket_callout, :action, event: event, builtin_key: "certificate",
                                                       title: "Certificate of completion", resource: connected)

        get registration_certificate_path(registration.slug)

        expect(response.body).to include("Signed by Christy Turek Rials")
        expect(response.body).to include("/rails/active_storage/representations/")
      end

      it "shows the chooser with the training certificate and CE confirmation when CE applies" do
        event.update!(ce_hours_offered: 6)
        license = create(:professional_license, person: registration.registrant, number: "LIC-T")
        registration.continuing_education_registrations.create!(professional_license: license, hours: 6, cost_cents: 0)

        get registration_certificate_path(registration.slug)

        expect(response.body).to include("Certificate of training")
        expect(response.body).to include("CE confirmation of attendance")
        expect(response.body).not_to include("Continuing Education Provider #")
        # The branded document itself is one click away, not inline on the chooser.
        expect(response.body).not_to include("certificate-training-border")
      end

      it "overrides the committed training border with an uploaded frame" do
        frame = create(:resource, role: "training_frame", hidden_from_search: true)
        create(:primary_asset, :with_file, owner: frame)

        get registration_certificate_path(registration.slug)

        expect(response.body).not_to include("certificate-training-border")
        expect(response.body).to include("/rails/active_storage/blobs/")
      end
    end

    context "for an on-demand facilitator training event" do
      let(:event) { create(:event, :ended, facilitator_training: true, on_demand: true, title: "On-Demand Windows Facilitator Training 2027") }

      it "renders the on-demand certificate frame with the live course title" do
        get registration_certificate_path(registration.slug)

        expect(response).to have_http_status(:success)
        expect(response.body).to include("certificate-ondemand-border")
        expect(response.body).to include("Certificate of Completion")
        expect(response.body).to include("presented to")
        expect(response.body).to include(registration.registrant.full_name)
        expect(response.body).to include("On-Demand Windows Facilitator Training 2027")
        # Not the scheduled-training frame, nor the default completion copy.
        expect(response.body).not_to include("certificate-training-border")
        expect(response.body).not_to include("This certifies that")
      end

      it "dates it to the day they were marked attended, not the event's dates" do
        registration.update_columns(status: "attended", marked_attended_on: Date.new(2026, 3, 3))

        get registration_certificate_path(registration.slug)

        expect(response.body).to include("Completed March 3, 2026")
        expect(response.body).not_to include(event.decorate.short_date_range)
      end

      it "overrides the committed on-demand border with an uploaded frame" do
        frame = create(:resource, role: "on_demand_frame", hidden_from_search: true)
        create(:primary_asset, :with_file, owner: frame)

        get registration_certificate_path(registration.slug)

        expect(response.body).not_to include("certificate-ondemand-border")
        expect(response.body).to include("/rails/active_storage/blobs/")
      end

      it "never shows a signature, even when the training signatures record exists" do
        resource = create(:resource, role: "training_signatures", hidden_from_search: true)
        create(:primary_asset, :with_file, owner: resource)

        get registration_certificate_path(registration.slug)

        expect(response).to have_http_status(:success)
        expect(response.body).not_to include("Signed by Christy Turek Rials")
        expect(response.body).not_to include("/rails/active_storage")
      end
    end

    it "uses the default completion certificate for non-training events" do
      get registration_certificate_path(registration.slug)

      expect(response.body).to include("This certifies that")
      expect(response.body).not_to include("AWBW Facilitator Certification Training")
    end

    it "renders an uploaded other-events frame full-bleed for non-training events" do
      frame = create(:resource, role: "other_frame", hidden_from_search: true)
      create(:primary_asset, :with_file, owner: frame)

      get registration_certificate_path(registration.slug)

      expect(response.body).to include("This certifies that")
      expect(response.body).to include("/rails/active_storage/blobs/")
    end
  end

  describe "GET /registration/:slug/ce/certificate/:ce_registration_id" do
    let(:event) { create(:event, :ended, facilitator_training: true, ce_hours_offered: 6) }
    let(:registration) { create(:event_registration, event: event, status: "attended") }
    let(:license) { create(:professional_license, person: registration.registrant, kind: "LCSW", number: "86747") }
    let(:ce_registration) { registration.continuing_education_registrations.create!(professional_license: license, hours: 6, cost_cents: 0) }

    it "renders the CE confirmation of attendance once the credit is earned" do
      get registration_ce_certificate_path(registration.slug, ce_registration)

      expect(response).to have_http_status(:success)
      expect(response.body).to include("Continuing Education Confirmation of Attendance")
      expect(response.body).to include("This certifies that the above-named participant")
      expect(response.body).to include(registration.registrant.full_name)
      expect(response.body).to include("LCSW 86747")
      expect(response.body).to include(Setting.ce_administrator_title)
      expect(response.body).to include("6 hours")
    end

    it "prints the training dates without the weekday" do
      get registration_ce_certificate_path(registration.slug, ce_registration)

      dates = Nokogiri::HTML(response.body).at_xpath("//p[span[text()='Dates:']]").text
      expect(dates).to match(/\d{4}/)
      expect(dates).not_to match(/\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)\b/)
    end

    it "links the certificate from the CE page with a preview of it" do
      ce_registration
      get registration_ce_path(registration.slug)

      expect(response.body).to include("View your CE certificate")
      expect(response.body).to include("Continuing Education Confirmation of Attendance")
      expect(response.body).to include(registration_ce_certificate_path(registration.slug, ce_registration))
    end

    it "says on the CE page why a locked certificate isn't ready" do
      registration.update!(status: "registered")
      ce_registration
      get registration_ce_path(registration.slug)

      expect(response.body).to include("fa-lock")
      expect(response.body).to include("Unlocks once your attendance is confirmed")
    end

    it "prints the issuing address the app settings point at" do
      org = create(:organization)
      Setting.create!(organization: org,
                      return_address: create(:address, addressable: org, street_address: "5 Issuer Way",
                                                       city: "Springfield", state: "IL", zip_code: "62704"))

      get registration_ce_certificate_path(registration.slug, ce_registration)

      expect(response.body).to include("5 Issuer Way, Springfield, IL 62704")
    end

    it "prints the provider number the app settings hold" do
      Setting.create!(ce_provider_number: "9000123")

      get registration_ce_certificate_path(registration.slug, ce_registration)

      expect(response.body).to include("Provider # 9000123")
    end

    it "leaves the provider line off until an admin enters the number" do
      get registration_ce_certificate_path(registration.slug, ce_registration)

      expect(response.body).not_to include("Continuing Education Provider #")
    end

    it "prints the accreditor's required wording from the app settings" do
      Setting.create!(ce_provider_number: "9000123", ce_accreditation_abbreviation: "CAMFT")

      get registration_ce_certificate_path(registration.slug, ce_registration)

      expect(response.body).to include("CAMFT-approved Continuing Education Provider # 9000123")
    end

    it "signs it with the person the app settings name" do
      administrator = create(:person, first_name: "Robin", last_name: "Signer")
      Setting.create!(ce_administrator: administrator)

      get registration_ce_certificate_path(registration.slug, ce_registration)

      expect(response.body).to include("Robin Signer, CE Administrator")
    end

    it "lists only the event staff titled as facilitators" do
      facilitator = create(:person, first_name: "Rudy", last_name: "Hernandez")
      greeter = create(:person, first_name: "Sam", last_name: "Greeter")
      create(:event_staff, event: event, person: facilitator, title: "Lead Facilitator")
      create(:event_staff, event: event, person: greeter, title: "Greeter")

      get registration_ce_certificate_path(registration.slug, ce_registration)

      expect(response.body).to include("Rudy Hernandez")
      expect(response.body).not_to include("Sam Greeter")
    end

    it "shows the pending conditions until the credit is earned" do
      registration.update!(status: "registered")

      get registration_ce_certificate_path(registration.slug, ce_registration)

      expect(response).to have_http_status(:success)
      expect(response.body).to include("unlocks once these are met")
      expect(response.body).to include("Your CE payment is received in full")
      expect(response.body).not_to include("This certifies that the above-named participant")
    end

    it "renders the CE administrator signature from its own resource as a normalized web image" do
      resource = create(:resource, role: "ce_signatures", hidden_from_search: true)
      create(:primary_asset, :with_file, owner: resource)

      get registration_ce_certificate_path(registration.slug, ce_registration)

      # The :card webp variant representation (format-normalized), not the raw
      # blob, so an upload a browser can't render in an <img> (e.g. a HEIC phone
      # photo) still displays.
      expect(response.body).to include("/rails/active_storage/representations/")
      expect(response.body).not_to include("/rails/active_storage/blobs/")
      expect(response.body).to include("Signed by CE Administrator")
    end

    it "leaves the signature line blank when the training certificate's strip exists but the CE resource doesn't" do
      training = create(:resource, role: "training_signatures", hidden_from_search: true)
      create(:primary_asset, :with_file, owner: training)

      get registration_ce_certificate_path(registration.slug, ce_registration)

      expect(response).to have_http_status(:success)
      expect(response.body).not_to include("/rails/active_storage")
    end

    it "renders an uploaded CE certificate frame full-bleed, keeping the live content" do
      frame = create(:resource, role: "ce_frame", hidden_from_search: true)
      create(:primary_asset, :with_file, owner: frame)

      get registration_ce_certificate_path(registration.slug, ce_registration)

      expect(response.body).to include("Continuing Education Confirmation of Attendance")
      expect(response.body).to include(registration.registrant.full_name)
      expect(response.body).to include("/rails/active_storage/blobs/")
    end

    it "returns to the certificate chooser when reached from it" do
      get registration_ce_certificate_path(registration.slug, ce_registration, return_to: "certificate")

      expect(response.body).to include("Back to certificates")
      expect(response.body).to include(registration_certificate_path(registration.slug))
    end

    it "omits the signature (no error) when the admin-managed record isn't present" do
      get registration_ce_certificate_path(registration.slug, ce_registration)

      expect(response).to have_http_status(:success)
      expect(response.body).not_to include("/rails/active_storage")
    end

    it "redirects to the CE page when the id doesn't name a CE registration on this registration" do
      get registration_ce_certificate_path(registration.slug, 0)

      expect(response).to redirect_to(registration_ce_path(registration.slug))
    end
  end

  describe "POST /registration/:slug/ce/license" do
    let(:event) { create(:event) }

    context "with a CE registration on file" do
      before do
        license = create(:professional_license, person: registration.registrant, number: nil)
        create(:continuing_education_registration, event_registration: registration, professional_license: license)
      end

      it "saves the license and mirrors it onto the CE form answer" do
        post registration_ce_license_path(registration.slug),
          params: { license_number: "LIC-999", license_kind: "LCSW", license_issuing_state: "TN" }

        expect(response).to redirect_to(registration_ce_path(registration.slug))
        expect(flash[:notice]).to eq("License saved.")
        expect(registration.reload.continuing_education_registrations.first.professional_license.number).to eq("LIC-999")
      end

      it "mirrors the number onto this event's newest CE submission only" do
        ce_form = FormBuilderService.new(name: "CE request", sections: %i[continuing_education], role: "continuing_education").call
        EventForm.create!(event: event, form: ce_form, role: "continuing_education")
        field = ce_form.form_fields.find_by!(field_identifier: "ce_license_number")
        submit = ->(on_event, at) do
          create(:form_submission, form: ce_form, person: registration.registrant, event: on_event, role: "continuing_education", created_at: at)
            .tap { |submission| submission.form_answers.create!(form_field: field, submitted_answer: "OLD") }
        end
        older = submit.(event, 2.days.ago)
        newest = submit.(event, 1.day.ago)
        other_event = submit.(create(:event), 1.hour.ago)

        post registration_ce_license_path(registration.slug), params: { license_number: "LIC-999", license_kind: "LCSW" }

        answer = ->(submission) { submission.form_answers.find_by(form_field: field).submitted_answer }
        expect([ answer.(older), answer.(newest), answer.(other_event) ]).to eq(%w[OLD LIC-999 OLD])
      end

      it "refuses to change the license once the certificate has been issued" do
        registration.continuing_education_registrations.first.update!(certificate_sent_at: Time.current)

        post registration_ce_license_path(registration.slug), params: { license_number: "LIC-999" }

        expect(response).to redirect_to(registration_ce_path(registration.slug))
        expect(flash[:alert]).to include("can no longer be changed here")
      end
    end

    context "when no CE registration exists" do
      it "redirects to the CE page" do
        post registration_ce_license_path(registration.slug), params: { license_number: "LIC-999" }

        expect(response).to redirect_to(registration_ce_path(registration.slug))
      end
    end
  end

  describe "POST /registration/:slug/ce/request" do
    context "when the event offers CE hours" do
      let(:event) { create(:event, ce_hours_offered: 6, ce_hours_cost_cents: 15_000) }

      it "creates a CE registration against a placeholder license and redirects" do
        expect(registration.continuing_education_registrations).to be_empty

        post registration_ce_request_path(registration.slug)

        expect(response).to redirect_to(registration_ce_path(registration.slug))
        expect(flash[:notice]).to eq("Continuing education credit requested.")
        expect(registration.reload.continuing_education_registrations.count).to eq(1)
      end

      it "doesn't create a second CE registration if one already exists" do
        license = create(:professional_license, person: registration.registrant)
        create(:continuing_education_registration, event_registration: registration, professional_license: license)

        expect { post registration_ce_request_path(registration.slug) }
          .not_to change { registration.reload.continuing_education_registrations.count }
      end
    end

    context "when the event offers no CE hours" do
      let(:event) { create(:event) }

      it "redirects without creating a CE registration" do
        post registration_ce_request_path(registration.slug)

        expect(response).to redirect_to(registration_ce_path(registration.slug))
        expect(registration.reload.continuing_education_registrations).to be_empty
      end
    end
  end
end
