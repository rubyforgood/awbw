require "rails_helper"

RSpec.describe "Events::BulkPaymentFormSubmissions", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:event) { create(:event, cost_cents: 0) }
  let(:form) { create(:form) }
  # The bulk payment view only renders a known set of payer fields, so the
  # min-word rule is exercised through the organization field (free-form text).
  let!(:org_field) do
    create(:form_field, form: form, answer_type: :free_form_input_one_line,
           field_identifier: "organization_name", name: "Organization",
           required: true, min_words: 5)
  end
  let!(:payment_method_field) do
    field = create(:form_field, form: form, answer_type: :single_select_radio,
                   field_identifier: "payment_method", name: "Payment method",
                   required: false)
    FormBuilderService::PAYMENT_METHOD_OPTIONS.each do |option_name|
      field.form_field_answer_options.create!(answer_option: AnswerOption.find_or_create_by!(name: option_name))
    end
    field
  end
  let!(:payer_first_name_field) do
    create(:form_field, form: form, answer_type: :free_form_input_one_line,
           field_identifier: "first_name", name: "Payer first name",
           required: false)
  end
  let!(:payer_last_name_field) do
    create(:form_field, form: form, answer_type: :free_form_input_one_line,
           field_identifier: "last_name", name: "Payer last name",
           required: false)
  end
  let!(:payer_email_field) do
    create(:form_field, form: form, answer_type: :free_form_input_one_line,
           field_identifier: "primary_email", name: "Payer email",
           required: false)
  end

  before do
    EventForm.create!(event: event, form: form, role: "bulk_payment")
    sign_in admin
  end

  def post_bulk_payment(answer)
    post event_bulk_payment_path(event),
         params: { bulk_payment: { Honeypot::FIELD_NAME => "", form_fields: { org_field.id.to_s => answer } } }
  end

  describe "POST create change attribution" do
    it "records a signed-out payer's writes against the bulk payment submission" do
      sign_out admin
      tracked = []
      allow_any_instance_of(Ahoy::Tracker).to receive(:track) { |_tracker, name, props| tracked << [ name, props ] }

      post event_bulk_payment_path(event), params: { bulk_payment: { Honeypot::FIELD_NAME => "", form_fields: {
        org_field.id.to_s => "this answer has enough words for validation",
        payer_first_name_field.id.to_s => "Jane",
        payer_last_name_field.id.to_s => "Doe",
        payer_email_field.id.to_s => "jane@example.com"
      } } }

      person_event = tracked.find { |name, _| name == "create.person" }
      expect(person_event&.last&.dig(:form_submission_id)).to eq(FormSubmission.bulk_payment.last.id)
    end
  end

  describe "POST create with the honeypot tripped" do
    it "silently bounces a bot without recording a submission" do
      expect {
        post event_bulk_payment_path(event),
             params: { bulk_payment: { Honeypot::FIELD_NAME => "http://spam.example",
                                       form_fields: { org_field.id.to_s => "this answer easily has plenty of words" } } }
      }.not_to change(FormSubmission, :count)

      expect(response).to redirect_to(new_event_bulk_payment_path(event))
    end
  end

  describe "POST create with a minimum word count" do
    it "rejects an answer with too few words" do
      post_bulk_payment("not quite enough")

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("must be at least 5 words")
    end

    it "does not flag an answer that meets the minimum" do
      post_bulk_payment("this answer easily has plenty of words")

      expect(response.body).not_to include("must be at least 5 words")
    end
  end

  describe "GET new" do
    it "shows the minimum word hint below the field" do
      get new_event_bulk_payment_path(event)

      expect(response.body).to include("Minimum of 5 words.")
    end

    it "renders the field at its configured width" do
      org_field.update!(width: :half)

      get new_event_bulk_payment_path(event)

      expect(response.body).to include("md:col-span-6")
    end

    it "links to the event's registration form" do
      get new_event_bulk_payment_path(event)

      expect(response.body).to include(new_event_public_registration_path(event))
      expect(response.body).to include("Attending and haven't registered yet?")
    end

    it "hides the registration link once registration has closed" do
      event.update!(registration_close_date: 1.day.ago)

      get new_event_bulk_payment_path(event)

      expect(response.body).not_to include("Attending and haven't registered yet?")
    end

    context "when the signed-in user has their own registration for the event" do
      let(:admin) { create(:user, :admin, :with_person) }
      let!(:registration) { create(:event_registration, event: event, registrant: admin.person) }

      it "links straight to their own digital ticket" do
        get new_event_bulk_payment_path(event)

        expect(response.body).to include(registration_ticket_path(registration.slug))
        expect(response.body).to include("your digital ticket")
      end
    end

    it "falls back to the emailed-ticket note when the viewer has no registration" do
      get new_event_bulk_payment_path(event)

      expect(response.body).to include("we emailed you a confirmation")
    end
  end

  describe "POST create with credit card payment" do
    let(:admin) { create(:user, :admin, :with_person) }
    let(:event) { create(:event, cost_cents: 15_00) }
    let(:fake_session) { double(url: "https://checkout.stripe.com/test") }
    let(:checkout_args) { {} }
    let!(:count_field) do
      create(:form_field, form: form, answer_type: :free_form_input_one_line,
             field_identifier: "number_of_attendees", name: "Number of attendees", required: false)
    end
    let!(:attendees_field) do
      create(:form_field, form: form, answer_type: :free_form_input_one_line,
             field_identifier: "bulk_payment_attendees", name: "Attendees", required: false)
    end

    before do
      fake_processor = double
      allow(fake_processor).to receive(:checkout) do |args|
        checkout_args.merge!(args)
        fake_session
      end
      allow_any_instance_of(Person).to receive(:set_payment_processor)
      allow_any_instance_of(Person).to receive(:payment_processor).and_return(fake_processor)
    end

    def payer_params
      {
        payer_first_name_field.id.to_s => "Jane",
        payer_last_name_field.id.to_s => "Doe",
        payer_email_field.id.to_s => "jane@example.com"
      }
    end

    it "redirects to Stripe Checkout when paying by credit card" do
      post event_bulk_payment_path(event),
           params: { bulk_payment: { Honeypot::FIELD_NAME => "", form_fields: payer_params.merge(
             org_field.id.to_s => "this answer has enough words for validation",
             payment_method_field.id.to_s => "Credit card (now)"
           ) } }

      expect(response).to redirect_to("https://checkout.stripe.com/test")
      expect(response.status).to eq(303)
    end

    # The attendee list is unbounded and Stripe caps a metadata value at 500
    # characters, so it must never ride along in the checkout metadata — the
    # webhook re-derives it from the submission.
    it "keeps the attendee list out of the Stripe metadata and sends the count" do
      attendees = 12.times.map do |i|
        { "first_name" => "Person#{i}", "last_name" => "Attendee", "email" => "person#{i}@example.com" }
      end
      expect(attendees.to_json.length).to be > 500

      post event_bulk_payment_path(event),
           params: { bulk_payment: { Honeypot::FIELD_NAME => "", form_fields: payer_params.merge(
             org_field.id.to_s => "this answer has enough words for validation",
             payment_method_field.id.to_s => "Credit card (now)",
             count_field.id.to_s => "12",
             attendees_field.id.to_s => attendees.to_json
           ) } }

      expect(response).to redirect_to("https://checkout.stripe.com/test")

      metadata = checkout_args[:metadata]
      expect(metadata).not_to have_key(:attendees)
      expect(metadata).to include(
        form_submission_id: FormSubmission.bulk_payment.last.id,
        event_id: event.id,
        number_of_attendees: 12
      )
    end

    it "sends an identical resubmission of a paid submission to its ticket, not a second checkout" do
      params = { bulk_payment: { Honeypot::FIELD_NAME => "", form_fields: payer_params.merge(
        org_field.id.to_s => "this answer has enough words for validation",
        payment_method_field.id.to_s => "Credit card (now)"
      ) } }
      post event_bulk_payment_path(event), params: params
      submission = FormSubmission.bulk_payment.sole
      create(:payment, form_submission: submission, person: submission.person)

      post event_bulk_payment_path(event), params: params

      expect(response).to redirect_to(bulk_payment_ticket_path(submission.slug))
      expect(FormSubmission.bulk_payment.count).to eq(1)
    end

    it "does not redirect when payment method is not credit card" do
      post event_bulk_payment_path(event),
           params: { bulk_payment: { Honeypot::FIELD_NAME => "", form_fields: payer_params.merge(
             org_field.id.to_s => "this answer has enough words for validation",
             payment_method_field.id.to_s => "Check"
           ) } }

      expect(response).to have_http_status(:redirect)
      expect(response.location).to match(%r{/bulk_payment/})
      expect(flash[:notice]).to eq("Your payment information has been submitted.")
    end

    it "does not redirect to Stripe when event is free" do
      event.update!(cost_cents: 0)

      post event_bulk_payment_path(event),
           params: { bulk_payment: { Honeypot::FIELD_NAME => "", form_fields: payer_params.merge(
             org_field.id.to_s => "this answer has enough words for validation"
           ) } }

      expect(response).to have_http_status(:redirect)
      expect(response.location).to match(%r{/bulk_payment/})
    end
  end

  describe "GET new with the seeded bulk payment form" do
    let(:seeded_form) do
      FormBuilderService.new(name: "Bulk Payment", sections: %i[bulk_payment], role: "bulk_payment").call
    end

    before do
      # Payer fields are logged_out_only, so test the public (signed-out) view.
      sign_out admin
      EventForm.where(event: event).destroy_all
      EventForm.create!(event: event, form: seeded_form, role: "bulk_payment")
    end

    it "renders the optional payer phone field" do
      get new_event_bulk_payment_path(event)

      expect(response.body).to include("Phone")
    end

    it "labels the attendee fields with the 'Attendee' prefix" do
      get new_event_bulk_payment_path(event)

      expect(response.body).to include("Attendee first name", "Attendee last name", "Attendee email")
    end
  end

  describe "GET show" do
    # Public submitted-form view, reached by slug via ?slug= (mirrors public
    # registration). Backs to the ticket by default.
    let(:event) { create(:event, :publicly_visible, cost_cents: 1000) }
    let(:payer) { create(:person) }
    let!(:submission) { create(:form_submission, person: payer, form: form, event: event, role: "bulk_payment") }
    let!(:org_answer) do
      submission.form_answers.create!(form_field: org_field, submitted_answer: "Northside Shelter",
                                      question_name_when_answered: org_field.name)
    end

    def get_show
      get event_bulk_payment_path(event, slug: submission.slug)
    end

    context "as a signed-out viewer" do
      before { sign_out admin }

      it "renders the submitted form publicly via the slug" do
        get_show

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Payment submission")
        expect(response.body).to include("Northside Shelter")
      end

      it "backs to the ticket by default" do
        get_show

        expect(response.body).to include(bulk_payment_ticket_path(submission.slug))
        expect(response.body).to include("Back to ticket")
      end

      it "404s for an unknown slug" do
        get event_bulk_payment_path(event, slug: "nope")

        expect(response).to have_http_status(:not_found)
      end

      it "404s for a blank slug, even when a slugless bulk payment exists" do
        submission.update_columns(slug: nil)

        get event_bulk_payment_path(event)

        expect(response).to have_http_status(:not_found)
      end

      it "does not let a signed-out viewer reach a submission by id" do
        get event_bulk_payment_path(event, submission_id: submission.id)

        expect(response).to redirect_to(root_path)
      end
    end

    context "as an admin viewing a slugless submission by id" do
      before { submission.update_columns(slug: nil) }

      it "renders the same submission partial without a ticket back link" do
        get event_bulk_payment_path(event, submission_id: submission.id, return_to: "bulk_payments")

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Payment submission")
        expect(response.body).to include("Northside Shelter")
        expect(response.body).not_to include("Back to ticket")
        expect(response.body).to include("Back to bulk payments")
      end
    end

    context "as an admin arriving from the dashboard" do
      it "shows a Back to ticket link plus a second Back to bulk payments link" do
        get event_bulk_payment_path(event, slug: submission.slug, return_to: "bulk_payments")

        expect(response.body).to include("Back to ticket")
        expect(response.body).to include("Back to bulk payments")
      end
    end
  end

  describe "GET ticket" do
    let(:event) { create(:event, :publicly_visible, cost_cents: 1000, title: "Spring Workshop") }
    let(:payer) { create(:person) }
    let(:attendees_json) do
      [ { "first_name" => "Jordan", "last_name" => "Rivers", "email" => "jordan@example.com" } ].to_json
    end
    let!(:submission) { create(:form_submission, person: payer, form: form, event: event, role: "bulk_payment") }
    let!(:attendees_field) do
      create(:form_field, form: form, answer_type: :free_form_input_one_line,
             field_identifier: "bulk_payment_attendees", name: "Attendees", required: false)
    end

    before do
      submission.form_answers.create!(form_field: attendees_field, submitted_answer: attendees_json,
                                      question_name_when_answered: "Attendees")
      sign_out admin
    end

    def get_ticket
      get bulk_payment_ticket_path(submission.slug)
    end

    it "renders the ticket for the public payer using the slug" do
      get_ticket

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Payment ticket")
      expect(response.body).to include("Spring Workshop")
    end

    it "lists the registrants" do
      get_ticket

      expect(response.body).to include("Jordan Rivers")
      expect(response.body).to include("jordan@example.com")
    end

    it "shows the payer's name, organization, and registrants-covered count" do
      submission.form_answers.create!(form_field: payer_first_name_field, submitted_answer: "Alex",
                                      question_name_when_answered: "Payer first name")
      submission.form_answers.create!(form_field: payer_last_name_field, submitted_answer: "Chen",
                                      question_name_when_answered: "Payer last name")
      submission.form_answers.create!(form_field: org_field, submitted_answer: "Bright Futures Academy",
                                      question_name_when_answered: "Organization")

      get_ticket

      expect(response.body).to include("Payer")
      expect(response.body).to include("Alex Chen")
      expect(response.body).to include("Bright Futures Academy")
      # One attendee is listed and no explicit count is set, so the covered count is 1.
      expect(response.body).to include("Covering 1 registrant")
    end

    it "does not show per-person actions like cancelling a registration" do
      get_ticket

      expect(response.body).not_to include("Cancel registration")
    end

    it "shows payment pending when a payment exists but nothing is allocated yet" do
      create(:payment, form_submission: submission, person: payer,
                       amount_cents: 1000, amount_cents_remaining: 1000)

      get_ticket

      expect(response.body).to include("Payment pending")
      expect(response.body).not_to include("Payment received")
    end

    it "shows payment received once the payment is allocated to a registration" do
      create(:payment, form_submission: submission, person: payer,
                       amount_cents: 1000, amount_cents_remaining: 0)

      get_ticket

      expect(response.body).to include("Payment received")
    end

    it "links the invoice back to the ticket" do
      get_ticket

      expect(response.body).to include("return_to=bulk_payment_ticket")
    end

    it "links 'View your form responses' to the public submission page" do
      get_ticket

      expect(response.body).to include("View your form responses")
      expect(response.body).to include(event_bulk_payment_path(event, slug: submission.slug))
    end

    # Bulk payment payers routinely have no account, so `person` is nil on their
    # own ticket — the page has to fall back to the name they typed.
    it "renders for an account-less payer, showing the name they typed" do
      anon = create(:form_submission, person: nil, form: form, event: event, role: "bulk_payment")
      anon.form_answers.create!(form_field: payer_first_name_field, submitted_answer: "Dana")
      anon.form_answers.create!(form_field: payer_last_name_field, submitted_answer: "Doe")

      get bulk_payment_ticket_path(anon.slug)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Dana Doe")
    end

    it "falls back to a placeholder when an account-less payer typed no name" do
      anon = create(:form_submission, person: nil, form: form, event: event, role: "bulk_payment")

      get bulk_payment_ticket_path(anon.slug)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Anonymous payer")
    end

    it "returns 404 for an unknown slug" do
      get bulk_payment_ticket_path("nope")

      expect(response).to have_http_status(:not_found)
    end

    it "adds a Back to bulk payments eyebrow when arriving from the dashboard" do
      get bulk_payment_ticket_path(submission.slug, return_to: "bulk_payments", expand: submission.id)

      expect(response.body).to include("Back to event")
      expect(response.body).to include("Back to bulk payments")
    end

    context "as an admin" do
      before { sign_in admin }

      it "shows the admin allocations section" do
        get_ticket

        expect(response.body).to include("Payment allocations")
      end
    end
  end

  describe "POST resend_confirmation" do
    let(:event) { create(:event, :publicly_visible, cost_cents: 1000) }
    let(:payer) { create(:person, email: "payer@example.com") }
    let!(:submission) { create(:form_submission, person: payer, form: form, event: event, role: "bulk_payment") }

    before { sign_out admin }

    it "re-sends the payer confirmation and returns to the ticket" do
      expect {
        post bulk_payment_resend_confirmation_path(submission.slug)
      }.to change(Notification, :count).by(1)

      expect(response).to redirect_to(bulk_payment_ticket_path(submission.slug))
      expect(flash[:notice]).to eq("Confirmation email sent.")
    end

    it "re-sends to the typed email when the payer has no account" do
      anon = create(:form_submission, person: nil, form: form, event: event, role: "bulk_payment")
      anon.form_answers.create!(form_field: payer_email_field, submitted_answer: "dana@example.com")

      expect {
        post bulk_payment_resend_confirmation_path(anon.slug)
      }.to change(Notification, :count).by(1)

      expect(response).to redirect_to(bulk_payment_ticket_path(anon.slug))
      expect(flash[:notice]).to eq("Confirmation email sent.")
    end
  end
end
