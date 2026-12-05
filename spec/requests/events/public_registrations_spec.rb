require "rails_helper"

RSpec.describe "Events::PublicRegistrations", type: :request do
  # A guest registering on a free event so we exercise the bare create path
  # without payment or auth.
  let(:event) { create(:event, cost_cents: 0) }
  let(:form) { create(:form) }
  let!(:essay_field) do
    create(:form_field, form: form, answer_type: :free_form_input_paragraph,
           name: "Tell us why you'd like to attend", required: true, min_words: 5)
  end

  before { EventForm.create!(event: event, form: form, role: "registration") }

  def post_registration(answer)
    post event_public_registration_path(event),
         params: { public_registration: { Honeypot::FIELD_NAME => "", form_fields: { essay_field.id.to_s => answer } } }
  end

  describe "POST create with a minimum word count" do
    it "rejects an answer with too few words" do
      expect {
        post_registration("not quite enough")
      }.not_to change(EventRegistration, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("must be at least 5 words")
    end

    it "does not flag an answer that meets the minimum" do
      post_registration("this answer has plenty of words")

      expect(response.body).not_to include("must be at least 5 words")
    end
  end

  describe "POST create with an answer longer than its database column" do
    # A real registration form maps answers onto person/address columns; `city`
    # and friends are varchar(255). An over-length answer used to 500 with
    # ActiveRecord::ValueTooLong — it should re-render the form with an error.
    # These optional fields carry the identifiers the service maps to columns.
    %w[first_name last_name primary_email mailing_street mailing_city mailing_state mailing_zip].each do |identifier|
      let!("#{identifier}_field".to_sym) do
        create(:form_field, form: form, field_identifier: identifier, name: identifier.humanize, required: false)
      end
    end

    def fid(key)
      form.form_fields.find_by!(field_identifier: key).id.to_s
    end

    it "re-renders the form with an error instead of raising" do
      expect {
        post event_public_registration_path(event),
             params: { public_registration: { Honeypot::FIELD_NAME => "", form_fields: {
               essay_field.id.to_s => "this answer has plenty of words",
               fid("first_name") => "Pat",
               fid("last_name") => "Lee",
               fid("primary_email") => "pat@example.com",
               fid("mailing_street") => "1 Main St",
               fid("mailing_city") => "a" * 256,
               fid("mailing_state") => "CA",
               fid("mailing_zip") => "90001"
             } } }
      }.not_to change(EventRegistration, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to match(/city is too long/i)
    end
  end

  describe "POST create error presentation" do
    it "wires the error flash band to auto-scroll into view on failure" do
      post_registration("too few")

      expect(response).to have_http_status(:unprocessable_content)
      # The form-errors Stimulus controller rides on the error flash band so it
      # scrolls itself into view on connect.
      expect(response.body).to match(/role="alert"[^>]*data-controller="form-errors"/)
    end

    it "shows no error band on a successful submission" do
      first = create(:form_field, form: form, field_identifier: "first_name", name: "First name", required: false)
      last = create(:form_field, form: form, field_identifier: "last_name", name: "Last name", required: false)
      email = create(:form_field, form: form, field_identifier: "primary_email", name: "Email", required: false)

      post event_public_registration_path(event),
           params: { public_registration: { Honeypot::FIELD_NAME => "", form_fields: {
             essay_field.id.to_s => "this answer has plenty of words",
             first.id.to_s => "Pat",
             last.id.to_s => "Lee",
             email.id.to_s => "pat@example.com"
           } } }

      expect(response).to have_http_status(:redirect)
      expect(response.body).not_to include('data-controller="form-errors"')
    end
  end

  describe "POST create with a maximum character count" do
    let!(:bio_field) do
      create(:form_field, form: form, answer_type: :free_form_input_one_line,
             name: "Nickname", required: false, max_characters: 10)
    end

    def post_bio(answer)
      post event_public_registration_path(event),
           params: { public_registration: { Honeypot::FIELD_NAME => "", form_fields: {
             essay_field.id.to_s => "this answer has plenty of words",
             bio_field.id.to_s => answer
           } } }
    end

    it "rejects an answer that is too long" do
      expect {
        post_bio("a" * 11)
      }.not_to change(EventRegistration, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("must be 10 characters or fewer")
    end

    it "does not flag an answer within the maximum" do
      post_bio("short")

      expect(response.body).not_to include("must be 10 characters or fewer")
    end
  end

  describe "POST create enforces the same settings on the scholarship form" do
    let(:scholarship_form) { create(:form, role: "scholarship") }
    let!(:scholarship_essay) do
      create(:form_field, form: scholarship_form, answer_type: :free_form_input_paragraph,
             name: "Describe your need", required: true, min_words: 8)
    end

    before { EventForm.create!(event: event, form: scholarship_form, role: "scholarship") }

    def post_with_scholarship(scholarship_answer)
      post event_public_registration_path(event),
           params: {
             scholarship_requested: "true",
             public_registration: { Honeypot::FIELD_NAME => "", form_fields: {
               essay_field.id.to_s => "this answer has plenty of words",
               scholarship_essay.id.to_s => scholarship_answer
             } }
           }
    end

    it "rejects a scholarship answer with too few words" do
      expect {
        post_with_scholarship("too short here")
      }.not_to change(EventRegistration, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("must be at least 8 words")
    end

    it "does not flag a scholarship answer that meets the minimum" do
      post_with_scholarship("this scholarship answer clearly has more than eight words total")

      expect(response.body).not_to include("must be at least 8 words")
    end

    context "when the registrant is signed in" do
      let(:user) { create(:user, :with_person) }

      before { sign_in user }

      it "persists the scholarship answers as a scholarship-role submission" do
        expect {
          post_with_scholarship("this scholarship answer clearly has more than eight words total")
        }.to change { FormSubmission.where(role: "scholarship").count }.by(1)

        submission = FormSubmission.where(role: "scholarship").last
        expect(submission.person).to eq(user.person)
        expect(submission.event).to eq(event)
        expect(submission.form_answers.find_by(form_field: scholarship_essay).submitted_answer)
          .to eq("this scholarship answer clearly has more than eight words total")
      end
    end
  end

  describe "POST create with credit card payment" do
    let(:user) { create(:user, :with_person) }
    let(:event) { create(:event, cost_cents: 15_00) }
    let(:form) { create(:form) }
    let!(:essay_field) do
      create(:form_field, form: form, answer_type: :free_form_input_paragraph,
             name: "Tell us why", required: true, min_words: 5)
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
    let(:fake_session) { double(url: "https://checkout.stripe.com/test", id: "cs_test_123") }

    before do
      sign_in user
      fake_processor = double(checkout: fake_session)
      allow_any_instance_of(Person).to receive(:set_payment_processor)
      allow_any_instance_of(Person).to receive(:payment_processor).and_return(fake_processor)
    end

    it "redirects to Stripe Checkout when paying by credit card" do
      post event_public_registration_path(event),
           params: { public_registration: { Honeypot::FIELD_NAME => "", form_fields: {
             essay_field.id.to_s => "this answer has enough words for validation",
             payment_method_field.id.to_s => "Credit card (now)"
           } } }

      expect(response).to redirect_to("https://checkout.stripe.com/test")
      expect(response.status).to eq(303)
    end

    it "does not redirect when payment method is not credit card" do
      post event_public_registration_path(event),
           params: { public_registration: { Honeypot::FIELD_NAME => "", form_fields: {
             essay_field.id.to_s => "this answer has enough words for validation",
             payment_method_field.id.to_s => "Check"
           } } }

      expect(response).to have_http_status(:redirect)
      expect(response.location).to match(%r{/registration/})
      expect(flash[:notice]).to eq("You have been successfully registered!")
    end

    it "does not redirect to Stripe when event is free" do
      event.update!(cost_cents: 0)

      post event_public_registration_path(event),
           params: { public_registration: { Honeypot::FIELD_NAME => "", form_fields: {
             essay_field.id.to_s => "this answer has enough words for validation"
           } } }

      expect(response).to have_http_status(:redirect)
      expect(response.location).to match(%r{/registration/})
    end
  end

  describe "GET new" do
    it "shows the minimum word hint below the field" do
      get new_event_public_registration_path(event)

      expect(response.body).to include("Minimum of 5 words.")
    end

    it "renders a section subtitle's list markup in a div, never inside a <p> (invalid nesting)" do
      create(:form_field, form: form, answer_type: :group_header, name: "Supplies",
             subtitle: "<ul><li>Bring glue</li></ul>")

      get new_event_public_registration_path(event)

      expect(response.body).to include("<li>Bring glue</li>")
      expect(response.body).not_to match(%r{<p[^>]*rich-label[^>]*>\s*<ul})
    end

    it "strips block markup from a section-header name that the heading can't hold" do
      create(:form_field, form: form, answer_type: :group_header, name: "<ul><li>Stripped</li></ul>Supplies")

      get new_event_public_registration_path(event)

      expect(response.body).to include("Supplies")
      expect(response.body).not_to include("<li>Stripped</li>")
    end

    # A double-click used to fire two POSTs and create duplicate people and
    # registrations. Turbo disables the submitter itself; a paid event leaves Turbo
    # for the Stripe redirect, so it needs the submit-once guard.
    it "leaves a free event's form to Turbo's own double-submit guard" do
      get new_event_public_registration_path(event)

      expect(response.body).to include('data-turbo-submits-with="Registering…"')
      expect(response.body).not_to include('data-turbo="false"')
      expect(response.body).not_to include('data-controller="submit-once"')
    end

    it "guards the form against double-submit on a paid event that opts out of Turbo" do
      event.update!(cost_cents: 5_000)

      get new_event_public_registration_path(event)

      expect(response.body).to include('data-controller="submit-once"')
      expect(response.body).to include('data-turbo="false"')
    end

    it "surfaces the CE deadlines on the continuing education section" do
      ce = FormBuilderService.new(name: "CE", sections: %i[continuing_education], role: "continuing_education").call
      event.event_forms.create!(form: ce, role: "continuing_education")
      event.update!(ce_hours_request_deadline: Date.new(2026, 7, 1),
                    ce_payment_due_deadline: ActiveSupport::TimeZone["Pacific Time (US & Canada)"].local(2026, 8, 15, 9, 0))

      get new_event_public_registration_path(event)

      expect(response.body).to include("Request CE credit by")
      expect(response.body).to include("July 1, 2026")
      expect(response.body).to include("Payment due by")
      expect(response.body).to include("August 15, 2026")
    end

    it "renders the CE license type, issuing-state dropdown, expiry date, and provide-later note" do
      ce = FormBuilderService.new(name: "CE", sections: %i[continuing_education], role: "continuing_education").call
      event.event_forms.create!(form: ce, role: "continuing_education")

      get new_event_public_registration_path(event)

      expect(response.body).to include("what is your license type?")
      expect(response.body).to include("In which state was your license issued?")
      expect(response.body).to include("Select a state") # issuing state renders as the US-states dropdown
      expect(response.body).to include('type="date"')     # expiry renders as a date input
      expect(response.body).to include("add or update them later")
    end

    it "renders the country question as a country dropdown" do
      create(:form_field, form: form, field_identifier: "mailing_country", name: "Country", required: false)

      get new_event_public_registration_path(event)

      expect(response.body).to include("Select a country")
      expect(response.body).to include('<option value="United States"')
    end

    it "keeps a submitted country selected when the form re-renders" do
      country = create(:form_field, form: form, field_identifier: "mailing_country", name: "Country", required: false)

      post event_public_registration_path(event),
           params: { public_registration: { Honeypot::FIELD_NAME => "", form_fields: { essay_field.id.to_s => "too few", country.id.to_s => "Canada" } } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to match(/<option value="Canada"\s+selected>/)
    end

    it "renders a structured details panel from known event data when enabled" do
      pacific = ActiveSupport::TimeZone["Pacific Time (US & Canada)"]
      start_date = 2.weeks.from_now.in_time_zone(pacific).change(hour: 9)
      end_date   = (start_date + 1.day).change(hour: 16, min: 30)
      event.update!(
        autoshow_registration_details: true,
        start_date: start_date,
        end_date: end_date,
        cost_cents: 150000,
        videoconference_url: "https://zoom.us/j/123",
        videoconference_label: "Zoom"
      )

      get new_event_public_registration_path(event)

      expect(response.body).to include("Platform:")
      expect(response.body).to include("Zoom")
      expect(response.body).to include("Fee:")
      expect(response.body).to include("$1,500")
      expect(response.body).to include("Registration closes")
    end

    it "pluralizes the date and time labels for a multi-day event" do
      pacific = ActiveSupport::TimeZone["Pacific Time (US & Canada)"]
      start_date = 2.weeks.from_now.in_time_zone(pacific).change(hour: 9)
      end_date   = (start_date + 1.day).change(hour: 16, min: 30)
      event.update!(autoshow_registration_details: true,
                    start_date: start_date,
                    end_date: end_date)

      get new_event_public_registration_path(event)

      expect(response.body).to include("Dates:")
      expect(response.body).to include("Times:")
    end

    it "uses singular date and time labels for a single-day event" do
      pacific = ActiveSupport::TimeZone["Pacific Time (US & Canada)"]
      day = 2.weeks.from_now.in_time_zone(pacific)
      event.update!(autoshow_registration_details: true,
                    start_date: day.change(hour: 9),
                    end_date: day.change(hour: 12))

      get new_event_public_registration_path(event)

      expect(response.body).to include("Date:")
      expect(response.body).to include("Time:")
      expect(response.body).not_to include("Dates:")
      expect(response.body).not_to include("Times:")
    end

    it "renders the event's date and fee hints as grey parentheticals" do
      event.update!(autoshow_registration_details: true,
                    cost_cents: 150000,
                    hint_dates: "must attend both days",
                    hint_registration_cost: "due within 3 weeks of registration")

      get new_event_public_registration_path(event)

      expect(response.body).to include("(must attend both days)")
      expect(response.body).to include("(due within 3 weeks of registration)")
    end

    it "omits the hint parentheticals when the event has none" do
      event.update!(autoshow_registration_details: true, cost_cents: 150000,
                    hint_dates: nil, hint_registration_cost: nil)

      get new_event_public_registration_path(event)

      expect(response.body).not_to include("must attend both days")
      expect(response.body).not_to include("due within 3 weeks")
    end

    it "hides the duplicate hero badges when the details panel is shown" do
      event.update!(autoshow_registration_details: true, cost_cents: 150000)

      get new_event_public_registration_path(event)

      # The fa-ticket cost badge only lives in the hero; the panel owns the fee now.
      expect(response.body).not_to include("fa-ticket")
      expect(response.body).to include("Fee:")
    end

    it "keeps the hero badges when the details panel is off" do
      event.update!(autoshow_registration_details: false, cost_cents: 150000)

      get new_event_public_registration_path(event)

      expect(response.body).to include("fa-ticket")
    end

    it "omits detail rows the event has no data for" do
      event.update!(autoshow_registration_details: true, cost_cents: nil, videoconference_url: nil, location: nil)

      get new_event_public_registration_path(event)

      expect(response.body).not_to include("Platform:")
      expect(response.body).not_to include("Fee:")
    end

    it "hides the details panel when the event has not enabled it" do
      event.update!(autoshow_registration_details: false, cost_cents: 150000)

      get new_event_public_registration_path(event)

      expect(response.body).not_to include("Fee:")
    end

    it "renders a dynamic-option field switched to single choice as radio buttons" do
      # additional_sectors sources its options dynamically from Sector
      # (it stores no answer options of its own). When such a field is changed
      # from checkbox to single-choice radio, the public form must still render
      # the dynamic options — otherwise the question shows up blank.
      sector_a = create(:sector, :published, name: "Healthcare")
      sector_b = create(:sector, :published, name: "Education")
      create(:form_field, form: form, answer_type: :single_select_radio,
             field_identifier: "additional_sectors", name: "Additional sectors",
             required: false)

      get new_event_public_registration_path(event)

      expect(response.body.scan(/type="radio"/).size).to be >= 2
      expect(response.body).to include(sector_a.name)
      expect(response.body).to include(sector_b.name)
      expect(response.body).to include(%(value="#{sector_a.id}"))
    end

    it "still renders a dynamic-option field as checkboxes" do
      create(:sector, :published, name: "Healthcare")
      create(:form_field, form: form, answer_type: :multi_select_checkbox,
             field_identifier: "additional_sectors", name: "Additional sectors",
             required: false)

      get new_event_public_registration_path(event)

      expect(response.body.scan(/type="checkbox"/).size).to be >= 1
      expect(response.body).to include("Healthcare")
    end

    it "renders the organization website as a text input so bare domains pass validation" do
      website_field = create(:form_field, form: form, answer_type: :free_form_input_one_line,
             field_identifier: "organization_website", name: "Organization website", required: false)

      get new_event_public_registration_path(event)

      input_id = "public_registration_form_fields_#{website_field.id}"
      website_input = response.body[/<input[^>]*id="#{input_id}"[^>]*>/]
      # type="url" makes browsers reject bare domains like "awbw.org"; a text
      # input with inputmode="url" keeps the URL keyboard without that rejection.
      expect(website_input).to include('type="text"')
      expect(website_input).to include('inputmode="url"')
      expect(website_input).not_to include('type="url"')
    end

    it "shows the maximum character hint below the field" do
      create(:form_field, form: form, answer_type: :free_form_input_paragraph,
             name: "Bio", required: false, max_characters: 250)

      get new_event_public_registration_path(event)

      expect(response.body).to include("Maximum of 250 characters.")
    end

    it "renders header and field-label HTML unescaped" do
      create(:form_field, form: form, answer_type: :group_header,
             name: %(Visit <a href="https://awbw.org">our site</a>))
      create(:form_field, form: form, answer_type: :free_form_input_one_line,
             name: "<em>About you</em>", required: false)

      get new_event_public_registration_path(event)

      expect(response.body).to include(%(<a href="https://awbw.org">our site</a>))
      expect(response.body).to include("<em>About you</em>")
      expect(response.body).to include("rich-label")
    end

    it "renders the form header HTML under the title" do
      form.update!(header: "<strong>Please complete all fields below.</strong>")

      get new_event_public_registration_path(event)

      expect(response.body).to include("<strong>Please complete all fields below.</strong>")
    end

    it "renders a category option's description under its checkbox" do
      category_type = create(:category_type, name: "AgeRange")
      create(:category, :published, category_type: category_type,
             name: "3-5", description: "Preschool and kindergarten")
      create(:form_field, form: form, answer_type: :multi_select_checkbox,
             field_identifier: "primary_age_group", name: "Primary Age Group(s) Served", required: false)

      get new_event_public_registration_path(event)

      expect(response.body).to include("Preschool and kindergarten")
    end

    it "reveals a 'please specify' text input for a radio field's Other option" do
      field = create(:form_field, form: form, answer_type: :single_select_radio,
             name: "Favorite color", required: false)
      [ "Red", "Other" ].each_with_index do |name, i|
        option = create(:answer_option, name: name, position: i)
        create(:form_field_answer_option, form_field: field, answer_option: option)
      end

      get new_event_public_registration_path(event)

      expect(response.body).to include('data-controller="specify-option"')
      expect(response.body).to include('data-specify-option-target="control"')
      expect(response.body).to include('placeholder="Please specify"')
    end

    it "reveals an option-specific text input for a named specify option" do
      field = create(:form_field, form: form, answer_type: :single_select_radio,
             name: "How did you hear about this AWBW training?", required: false)
      [ "Online Search", "Word of Mouth" ].each_with_index do |name, i|
        option = create(:answer_option, name: name, position: i)
        create(:form_field_answer_option, form_field: field, answer_option: option)
      end

      get new_event_public_registration_path(event)

      expect(response.body).to include('data-controller="specify-option"')
      expect(response.body).to include('placeholder="Please list the name of the person"')
      # The named option submits its own label, optionally with the typed text.
      expect(response.body).to match(/data-specify-option-target="control"[\s\S]*?value="Word of Mouth"|value="Word of Mouth"[\s\S]*?data-specify-option-target="control"/)
    end

    it "reveals the text input for a category-backed dynamic field's Other option" do
      # Dynamic fields source options from Category and use the category id as the
      # option value, so the Other option must be detected by its label, not value.
      category_type = create(:category_type, name: "AgeRange")
      create(:category, :published, category_type: category_type, name: "3-5")
      create(:category, :published, category_type: category_type, name: "Other")
      create(:form_field, form: form, answer_type: :multi_select_checkbox,
             field_identifier: "primary_age_group", name: "Primary Age Group(s) Served", required: false)

      get new_event_public_registration_path(event)

      expect(response.body).to include('data-controller="specify-option"')
      expect(response.body).to include('placeholder="Please specify"')
      # The Other option submits the literal "Other", not the category id.
      expect(response.body).to include('data-specify-option-target="control"')
      expect(response.body).to match(/data-specify-option-target="control"[\s\S]*?value="Other"|value="Other"[\s\S]*?data-specify-option-target="control"/)
    end

    it "omits the Other option from a dropdown field" do
      field = create(:form_field, form: form, answer_type: :single_select_dropdown,
             name: "Favorite color", required: false)
      [ "Red", "Other" ].each_with_index do |name, i|
        option = create(:answer_option, name: name, position: i)
        create(:form_field_answer_option, form_field: field, answer_option: option)
      end

      get new_event_public_registration_path(event)

      expect(response.body).to include("<option value=\"Red\"")
      expect(response.body).not_to include("<option value=\"Other\"")
    end

    it "does not add the specify controller to fields without a specify option" do
      field = create(:form_field, form: form, answer_type: :single_select_radio,
             name: "Favorite color", required: false)
      option = create(:answer_option, name: "Red", position: 0)
      create(:form_field_answer_option, form_field: field, answer_option: option)

      get new_event_public_registration_path(event)

      expect(response.body).not_to include('data-controller="specify-option"')
    end

    it "re-checks Other and prefills the text input after a validation error" do
      field = create(:form_field, form: form, answer_type: :single_select_radio,
             name: "Favorite color", required: true)
      [ "Red", "Other" ].each_with_index do |name, i|
        option = create(:answer_option, name: name, position: i)
        create(:form_field_answer_option, form_field: field, answer_option: option)
      end
      required = create(:form_field, form: form, answer_type: :free_form_input_one_line,
             name: "Name", required: true)

      post event_public_registration_path(event),
           params: { public_registration: { Honeypot::FIELD_NAME => "", form_fields: {
             field.id.to_s => "Other: chartreuse",
             required.id.to_s => ""
           } } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include('value="chartreuse"')
      # The Other radio is re-checked and its text input is not hidden.
      expect(response.body).not_to match(/placeholder="Please specify"[^>]*\bhidden\b/)
    end
  end

  describe "GET new payment method options" do
    # A paid event so the payment section is not stripped from the form.
    let(:event) { create(:event, cost_cents: 150_00) }
    let!(:payment_method_field) do
      field = create(:form_field, form: form, answer_type: :single_select_radio,
                     field_identifier: "payment_method", name: "Payment method",
                     required: false)
      FormBuilderService::PAYMENT_METHOD_OPTIONS.each do |option_name|
        field.form_field_answer_options.create!(answer_option: AnswerOption.find_or_create_by!(name: option_name))
      end
      field
    end

    it "does not offer 'Other' as a payment method" do
      expect(FormBuilderService::PAYMENT_METHOD_OPTIONS).not_to include("Other")
    end

    it "renders the remaining payment methods without 'Other'" do
      get new_event_public_registration_path(event)

      expect(response.body).to include(%(value="Check"))
      expect(response.body).not_to include(%(value="Other"))
    end

    it "still shows the payment method (without 'Other') for a scholarship registrant" do
      get new_event_public_registration_path(event, scholarship_requested: "true")

      expect(response.body).to include(%(value="Check"))
      expect(response.body).not_to include(%(value="Other"))
    end
  end

  describe "POST create with a file upload" do
    let!(:upload_field) do
      create(:form_field, :file_upload, form: form, name: "Photo of your creation", required: true)
    end
    %w[first_name last_name primary_email].each do |identifier|
      let!("#{identifier}_field".to_sym) do
        create(:form_field, form: form, field_identifier: identifier, name: identifier.humanize, required: false)
      end
    end

    def signed_id_for(fixture, content_type)
      ActiveStorage::Blob.create_and_upload!(
        io: File.open(Rails.root.join("spec/fixtures/files", fixture)),
        filename: fixture, content_type: content_type
      ).signed_id
    end

    def identity_answers
      {
        first_name_field.id.to_s => "Pat",
        last_name_field.id.to_s => "Lee",
        primary_email_field.id.to_s => "pat@example.com"
      }
    end

    it "carries an already-uploaded file back into the form re-rendered after an error" do
      signed_id = signed_id_for("sample.png", "image/png")

      post event_public_registration_path(event),
           params: { public_registration: { Honeypot::FIELD_NAME => "", form_fields: identity_answers.merge(
             essay_field.id.to_s => "too few",
             upload_field.id.to_s => signed_id
           ) } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include(%(name="public_registration[retained_uploads][#{upload_field.id}]"))
      expect(response.body).to include(signed_id)
      expect(response.body).to include("sample.png")
    end

    # An untouched file input still posts a blank value, so the retained id is
    # what keeps the earlier upload from being silently dropped.
    it "attaches the retained upload when the file input comes back blank" do
      signed_id = signed_id_for("sample.png", "image/png")

      post event_public_registration_path(event),
           params: { public_registration: {
             Honeypot::FIELD_NAME => "",
             form_fields: identity_answers.merge(
               essay_field.id.to_s => "this answer has plenty of words",
               upload_field.id.to_s => ""
             ),
             retained_uploads: { upload_field.id.to_s => signed_id }
           } }

      expect(response).to have_http_status(:redirect)
      answer = FormAnswer.find_by(form_field: upload_field)
      expect(answer.uploaded_file).to be_attached
      expect(answer.submitted_answer).to eq("sample.png")
    end

    it "re-renders with an error instead of raising on an unusable signed id" do
      post event_public_registration_path(event),
           params: { public_registration: { Honeypot::FIELD_NAME => "", form_fields: identity_answers.merge(
             essay_field.id.to_s => "this answer has plenty of words",
             upload_field.id.to_s => "not-a-signed-id"
           ) } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to match(/uploaded file/i)
    end
  end

  describe "GET show" do
    let(:person) { create(:person) }
    # The person_id lookup is the admin-side fallback for registrations that have
    # no slug, so these view as staff. Public access is by slug — see below.
    let(:admin) { create(:user, :admin) }

    before do
      create(:form_submission, person: person, form: form, event: event)
      sign_in admin
    end

    context "when nobody is signed in" do
      before { sign_out admin }

      # Person ids are sequential, so this lookup would otherwise let anyone walk
      # every registrant's answers (and now their uploaded files).
      it "does not serve a registration looked up by person id" do
        get event_public_registration_path(event, person_id: person.id)

        expect(response).to redirect_to(root_path)
      end

      it "still serves the registrant's own slug link" do
        registration = create(:event_registration, event: event, registrant: person)

        get event_public_registration_path(event, reg: registration.slug)

        expect(response).to have_http_status(:success)
      end
    end

    context "when a signed-in user who is neither the registrant nor staff looks it up by person id" do
      let(:other_user) { create(:user, :with_person) }

      before do
        sign_out admin
        sign_in other_user
      end

      it "does not serve another person's registration" do
        get event_public_registration_path(event, person_id: person.id)

        expect(response).to redirect_to(root_path)
      end
    end

    context "when the registrant views their own submission by person id" do
      let(:registrant_user) { create(:user, person: person) }

      before do
        sign_out admin
        sign_in registrant_user
      end

      it "serves the submission" do
        get event_public_registration_path(event, person_id: person.id)

        expect(response).to have_http_status(:success)
      end
    end

    # A returning registrant appends a new submission each time, so the default
    # view (no form_submission_id) opens their freshest answers.
    context "when the registrant re-registered" do
      let!(:older) do
        FormSubmission.find_by(person: person, form: form).tap do |submission|
          submission.update!(created_at: Time.zone.local(2026, 9, 1, 10))
          submission.form_answers.create!(form_field: essay_field, submitted_answer: "my older reasons")
        end
      end
      let!(:newer) do
        create(:form_submission, person: person, form: form, event: event, created_at: Time.zone.local(2026, 10, 2, 10)).tap do |submission|
          submission.form_answers.create!(form_field: essay_field, submitted_answer: "my newer reasons")
        end
      end

      it "opens the newest submission and collapses the earlier ones" do
        get event_public_registration_path(event, person_id: person.id)

        page = Nokogiri::HTML(response.body)
        collapsed = page.at_css("details#form-submission-#{older.id}")
        expect(response.body).to include("Earlier submissions")
        expect(collapsed).to be_present
        expect(collapsed["open"]).to be_nil
        expect(collapsed.text).to include("my older reasons").and include("September 01, 2026")
        expect(page.css("details").text).not_to include("my newer reasons")
        expect(response.body).to include("my newer reasons")
      end

      it "opens a named submission and collapses the rest" do
        get event_public_registration_path(event, person_id: person.id, form_submission_id: older.id)

        page = Nokogiri::HTML(response.body)
        expect(response.body).to include("Other submissions")
        expect(page.at_css("details#form-submission-#{newer.id}").text).to include("my newer reasons")
        expect(page.css("details").text).not_to include("my older reasons")
      end
    end

    context "when the registrant also paid for others with the bulk payment form" do
      let(:bulk_form) { create(:form, name: "Group payment form") }
      let!(:bulk_payment) do
        EventForm.create!(event: event, form: bulk_form, role: "bulk_payment")
        attendees_field = create(:form_field, form: bulk_form, field_identifier: "bulk_payment_attendees", name: "Attendees")
        create(:form_submission, person: person, form: bulk_form, event: event, role: "bulk_payment", created_at: 1.day.from_now).tap do |submission|
          submission.form_answers.create!(form_field: attendees_field,
            submitted_answer: [ { first_name: "Avery", last_name: "Attendee", email: "avery@example.com" } ].to_json)
        end
      end

      it "lists the bulk payment among their other submissions, with its attendees and ticket" do
        get event_public_registration_path(event, person_id: person.id)

        collapsed = Nokogiri::HTML(response.body).at_css("details#form-submission-#{bulk_payment.id}")
        expect(collapsed).to be_present
        expect(collapsed.at_css("summary").text).to include("Group payment form — Submitted on")
        expect(collapsed.text).to include("Avery").and include("avery@example.com")
        expect(collapsed.to_html).to include(bulk_payment_ticket_path(bulk_payment.slug))
      end

      it "leaves out another person's bulk payment" do
        bulk_payment.update!(person: create(:person))

        get event_public_registration_path(event, person_id: person.id)

        expect(response.body).not_to include("form-submission-#{bulk_payment.id}")
      end
    end

    it "shows no other submissions when there is only one" do
      get event_public_registration_path(event, person_id: person.id)

      expect(response.body).not_to include("Earlier submissions")
    end

    it "renders header and field-label HTML unescaped on the response page" do
      create(:form_field, form: form, answer_type: :group_header, name: "<strong>Your details</strong>")
      create(:form_field, form: form, answer_type: :free_form_input_one_line, name: "<em>Name</em>", required: false)

      get event_public_registration_path(event, person_id: person.id)

      expect(response).to have_http_status(:success)
      expect(response.body).to include("<strong>Your details</strong>")
      expect(response.body).to include("<em>Name</em>")
    end

    it "shows the question wording captured at submission time, not the reworded label" do
      submission = FormSubmission.find_by(person: person, form: form)
      submission.form_answers.create!(form_field: essay_field, submitted_answer: "my reasons",
                                      question_name_when_answered: "Why do you want to attend?")
      essay_field.update!(name: "Reworded after submission")

      get event_public_registration_path(event, person_id: person.id)

      expect(response.body).to include("Why do you want to attend?")
      expect(response.body).not_to include("Reworded after submission")
    end

    it "renders an uploaded file answer as an image preview and download link" do
      upload_field = create(:form_field, :file_upload, form: form, name: "Photo of your creation")
      submission = FormSubmission.find_by(person: person, form: form)
      answer = submission.form_answers.create!(form_field: upload_field, submitted_answer: "sample.png")
      answer.build_asset.tap do |asset|
        asset.file.attach(io: File.open(Rails.root.join("spec/fixtures/files/sample.png")),
                          filename: "sample.png", content_type: "image/png")
        asset.save!
      end

      get event_public_registration_path(event, person_id: person.id)

      expect(response).to have_http_status(:success)
      expect(response.body).to include("Photo of your creation")
      expect(response.body).to include("sample.png")
      expect(response.body).to include(rails_blob_path(answer.uploaded_file, only_path: true))
    end

    context "when the registrant filled out a separate scholarship form" do
      let(:scholarship_form) { create(:form, role: "scholarship") }
      let!(:scholarship_field) do
        create(:form_field, form: scholarship_form, answer_type: :free_form_input_paragraph,
               name: "Why do you need a scholarship?", required: false)
      end

      before do
        EventForm.create!(event: event, form: scholarship_form, role: "scholarship")
        submission = FormSubmission.create!(person: person, form: scholarship_form, event: event, role: "scholarship")
        submission.form_answers.create!(form_field: scholarship_field,
                                        submitted_answer: "Our agency training budget was cut.")
      end

      it "shows the scholarship application answers alongside the registration responses" do
        get event_public_registration_path(event, person_id: person.id)

        expect(response).to have_http_status(:success)
        expect(response.body).to include("Why do you need a scholarship?")
        expect(response.body).to include("Our agency training budget was cut.")
      end
    end

    context "when the scholarship answers were captured on the registration submission" do
      let(:scholarship_form) { create(:form, role: "scholarship") }
      let!(:scholarship_field) do
        create(:form_field, form: scholarship_form, section: "scholarship",
               answer_type: :free_form_input_paragraph, name: "Why do you need a scholarship?", required: false)
      end

      before do
        EventForm.create!(event: event, form: scholarship_form, role: "scholarship")
        # No separate scholarship submission — the answer hangs off the
        # registration submission, on a scholarship-form field.
        reg_submission = FormSubmission.find_by(person: person, form: form)
        reg_submission.form_answers.create!(form_field: scholarship_field,
                                            submitted_answer: "Our agency training budget was cut.")
      end

      it "still surfaces them in the scholarship application card" do
        get event_public_registration_path(event, person_id: person.id)

        expect(response).to have_http_status(:success)
        expect(response.body).to include("Scholarship application")
        expect(response.body).to include("Why do you need a scholarship?")
        expect(response.body).to include("Our agency training budget was cut.")
      end
    end

    it "does not render a scholarship section when there is no scholarship submission" do
      get event_public_registration_path(event, person_id: person.id)

      expect(response.body).not_to include("Scholarship application")
    end

    context "when reached from the admin org-linking popup" do
      let!(:registration) { create(:event_registration, event: event, registrant: person) }

      it "shows a back link to the org popup, carrying its own return_to" do
        get event_public_registration_path(event, person_id: person.id,
          return_to: "link_organization", link_org_return_to: "registrants")

        expect(response.body).to include("Back to linked organizations")
        expect(response.body).to include(link_organization_event_registration_path(registration, return_to: "registrants"))
      end

      it "omits the org-popup back link without the return_to marker" do
        get event_public_registration_path(event, person_id: person.id)

        expect(response.body).not_to include("Back to linked organizations")
      end
    end

    context "when viewed from the admin registrants roster" do
      let!(:registration) { create(:event_registration, event: event, registrant: person) }

      it "returns the eyebrow to the registrant's row instead of the ticket" do
        get event_public_registration_path(event, person_id: person.id,
          return_to: "registrants", return_registration_id: registration.id)

        expect(response.body).to include("Back to registrants")
        expect(response.body).to include("registrant-row-#{registration.id}")
        expect(response.body).to include("highlight=#{registration.id}")
        expect(response.body).not_to include("Back to ticket")
      end
    end

    context "when the registration transferred out" do
      let!(:registration) { create(:event_registration, event: event, registrant: person, status: "transferred_out") }
      let!(:destination) { create(:event_registration, registrant: person, transferred_from_registration: registration) }

      it "returns the eyebrow to the new registration's ticket" do
        sign_out admin

        get event_public_registration_path(event, reg: registration.slug)

        expect(response.body).to include("Back to ticket")
        expect(response.body).to include(registration_ticket_path(destination.slug))
      end
    end
  end

  describe "POST create stamps the submission id on lifecycle events" do
    def field(identifier)
      create(:form_field, form: form, field_identifier: identifier, name: identifier.humanize, required: false)
    end

    # One question per record the registration writes, so every smart-field-induced
    # change fires a lifecycle event we can assert carries the submission id.
    let!(:first_field) { field("first_name") }
    let!(:last_field) { field("last_name") }
    let!(:email_field) { field("primary_email") }
    let!(:ethnicity_field) { field("racial_ethnic_identity") }
    let!(:street_field) { field("mailing_street") }
    let!(:city_field) { field("mailing_city") }
    let!(:state_field) { field("mailing_state") }
    let!(:zip_field) { field("mailing_zip") }
    let!(:phone_field) { field("phone") }
    let!(:name_field) { field("organization_name") }
    let!(:website_field) { field("organization_website") }
    let!(:position_field) { field("organization_position") }
    let!(:sector_field) do
      create(:form_field, form: form, answer_type: :multi_select_checkbox,
             field_identifier: "additional_sectors", name: "Sectors", required: false)
    end
    let!(:age_field) do
      create(:form_field, form: form, answer_type: :multi_select_checkbox,
             field_identifier: "primary_age_group", name: "Age group", required: false)
    end

    let!(:organization) { create(:organization, name: "Riverside Community Arts", website_url: "old.example.com") }
    let!(:sector) { create(:sector, :published, name: "Healthcare") }
    let!(:age_type) { create(:category_type, :published, name: "AgeRange") }
    let!(:age_group) { create(:category, :published, name: "Adolescents (13-17)", category_type: age_type) }

    it "traces every record the registration wrote back to its form submission" do
      tracked = []
      allow_any_instance_of(Ahoy::Tracker).to receive(:track) do |_instance, name, props|
        tracked << [ name, props ]
      end

      post event_public_registration_path(event), params: { public_registration: { Honeypot::FIELD_NAME => "", form_fields: {
        essay_field.id.to_s => "this answer has more than five words",
        first_field.id.to_s => "Dana",
        last_field.id.to_s => "Ruiz",
        email_field.id.to_s => "dana@example.com",
        ethnicity_field.id.to_s => "Prefer not to say",
        street_field.id.to_s => "114 SE Alder St",
        city_field.id.to_s => "Portland",
        state_field.id.to_s => "OR",
        zip_field.id.to_s => "97214",
        phone_field.id.to_s => "5035550148",
        name_field.id.to_s => "Riverside Community Arts",
        website_field.id.to_s => "new.example.com",
        position_field.id.to_s => "Art therapist",
        sector_field.id.to_s => [ sector.id.to_s ],
        age_field.id.to_s => [ age_group.id.to_s ]
      } } }

      submission = FormSubmission.find_by!(form: form, event: event, role: "registration")

      lifecycle = tracked.select { |name, _| name.match?(/\A(create|update|destroy)\.[a-z_]+\z/) }
      record_types = lifecycle.map { |name, _| name.split(".").last }.uniq

      # Every kind of record a smart field touches must be represented…
      expect(record_types).to include(
        "person", "address", "contact_method", "organization", "affiliation",
        "sectorable_item", "categorizable_item", "event_registration", "form_submission"
      )

      # …and each of those events must trace back to this submission.
      unstamped = lifecycle.reject { |_name, props| props[:form_submission_id] == submission.id }
      expect(unstamped.map(&:first)).to be_empty
    end
  end

  describe "discount code" do
    let(:event) { create(:event, cost_cents: 10_000, discount_code: "SAVE50", discount_amount_cents: 2500) }
    let(:user) { create(:user, :with_person) }
    let(:form) { create(:form) }
    let!(:essay_field) do
      create(:form_field, form: form, answer_type: :free_form_input_paragraph,
             name: "Tell us why", required: true, min_words: 5)
    end
    let!(:first_name_field) do
      create(:form_field, form: form, field_identifier: "first_name", name: "First name", required: false)
    end
    let!(:last_name_field) do
      create(:form_field, form: form, field_identifier: "last_name", name: "Last name", required: false)
    end
    let!(:email_field) do
      create(:form_field, form: form, field_identifier: "primary_email", name: "Email", required: false)
    end
    let!(:payment_method_field) do
      field = create(:form_field, form: form, field_identifier: "payment_method",
                     name: "Payment method", required: false)
      FormBuilderService::PAYMENT_METHOD_OPTIONS.each do |option_name|
        field.form_field_answer_options.create!(answer_option: AnswerOption.find_or_create_by!(name: option_name))
      end
      field
    end
    let(:fake_session) { double(url: "https://checkout.stripe.com/test", id: "cs_test_123") }

    before do
      fake_processor = double(checkout: fake_session)
      allow_any_instance_of(Person).to receive(:set_payment_processor)
      allow_any_instance_of(Person).to receive(:payment_processor).and_return(fake_processor)
    end

    def post_with_code(code: nil, payment: nil, email: "pat-#{SecureRandom.hex(4)}@example.com")
      fields = {
        essay_field.id.to_s => "this answer has enough words for validation",
        first_name_field.id.to_s => "Pat",
        last_name_field.id.to_s => "Lee",
        email_field.id.to_s => email
      }
      fields[payment_method_field.id.to_s] = payment if payment

      params = { public_registration: { Honeypot::FIELD_NAME => "", form_fields: fields } }
      params[:discount_code] = code if code

      post event_public_registration_path(event), params: params
    end

    it "creates a discount allocation when code matches" do
      expect {
        post_with_code(code: "SAVE50", payment: "Credit card (now)")
      }.to change(Discount, :count).by(1)
        .and change(Allocation, :count).by(1)

      registration = EventRegistration.last
      expect(registration.discount_sum).to eq(2500)
      expect(registration.remaining_cost).to eq(7500)
    end

    it "charges the discounted amount to Stripe" do
      captured = nil
      fake_processor = double
      allow(fake_processor).to receive(:checkout) { |args| captured = args; fake_session }
      allow_any_instance_of(Person).to receive(:payment_processor).and_return(fake_processor)

      post_with_code(code: "SAVE50", payment: "Credit card (now)")

      expect(captured[:line_items].first[:price_data][:unit_amount]).to eq(7500)
    end

    it "ignores an invalid code" do
      expect {
        post_with_code(code: "WRONG", payment: "Credit card (now)")
      }.not_to change(Discount, :count)

      registration = EventRegistration.last
      expect(registration.remaining_cost).to eq(10_000)
    end

    it "matches case-insensitively" do
      expect {
        post_with_code(code: "save50", payment: "Credit card (now)")
      }.to change(Discount, :count).by(1)

      expect(EventRegistration.last.discount_sum).to eq(2500)
    end

    # The discount is a hard amount: a code larger than the balance is refused
    # (not silently capped or allocated past the cost), the registration still
    # stands, and no payment is taken.
    it "refuses a discount larger than the remaining cost" do
      event.update!(cost_cents: 5_000, discount_amount_cents: 10_000)

      expect {
        post_with_code(code: "SAVE50", payment: "Credit card (now)")
      }.not_to change(Discount, :count)

      registration = EventRegistration.last
      expect(registration.discount_sum).to eq(0)
      expect(registration.remaining_cost).to eq(5_000)
      expect(response).to have_http_status(:redirect)
      expect(response.location).to include(registration_ticket_path(registration.slug))
      expect(flash[:alert]).to match(/contact support/i)
    end

    it "applies a discount that exactly equals the remaining cost" do
      event.update!(cost_cents: 2_500, discount_amount_cents: 2_500)

      expect {
        post_with_code(code: "SAVE50", payment: "Credit card (later)")
      }.to change(Discount, :count).by(1)

      expect(EventRegistration.last.discount_sum).to eq(2_500)
      expect(EventRegistration.last.remaining_cost).to eq(0)
      expect(flash[:alert]).to be_nil
    end

    it "silently skips the code when nothing is owed" do
      email = "paid-#{SecureRandom.hex(4)}@example.com"
      person = create(:person, first_name: "Pat", last_name: "Lee", email: email)
      registration = create(:event_registration, event: event, registrant: person)
      create(:allocation, source: create(:payment), allocatable: registration, amount: event.cost_cents)

      expect {
        post_with_code(code: "SAVE50", payment: "Credit card (later)", email: email)
      }.not_to change(Discount, :count)

      expect(registration.reload.discount_sum).to eq(0)
      expect(response).to have_http_status(:redirect)
      expect(flash[:alert]).to be_nil
    end

    # One person re-submitting the form reuses their single event registration, so
    # the code must not stack a second discount onto it.
    it "applies the discount only once when the form is submitted twice" do
      email = "repeat-#{SecureRandom.hex(4)}@example.com"

      post_with_code(code: "SAVE50", payment: "Credit card (later)", email: email)
      expect(EventRegistration.count).to eq(1)

      expect {
        post_with_code(code: "SAVE50", payment: "Credit card (later)", email: email)
      }.not_to change(Discount, :count)

      expect(EventRegistration.count).to eq(1)
      expect(EventRegistration.last.discount_sum).to eq(2_500)
    end

    # "Once per event registration" is scoped to this event's promo. An unrelated
    # comp (no event) already on the registration must not block the code.
    it "applies the code when the registration already has an unrelated discount" do
      email = "manual-#{SecureRandom.hex(4)}@example.com"
      person = create(:person, first_name: "Pat", last_name: "Lee", email: email)
      registration = create(:event_registration, event: event, registrant: person)
      manual = create(:discount, amount_cents: 1_000)
      create(:allocation, source: manual, allocatable: registration, amount: 1_000)

      expect {
        post_with_code(code: "SAVE50", payment: "Credit card (later)", email: email)
      }.to change(Discount, :count).by(1)

      # The manual $10 comp plus the code's $25 — the code was not blocked.
      expect(registration.reload.discount_sum).to eq(3_500)
      expect(Discount.last.event).to eq(event)
    end

    it "skips the code on a transferred-in registration, keeping costs on the source" do
      event.update!(cost_cents: 2_000)
      email = "transfer-#{SecureRandom.hex(4)}@example.com"
      person = create(:person, first_name: "Pat", last_name: "Lee", email: email)
      source = create(:event_registration, event: create(:event, cost_cents: 10_000), registrant: person)
      destination = create(:event_registration, event: event, registrant: person,
        transferred_from_registration: source)

      expect {
        post_with_code(code: "SAVE50", payment: "Credit card (later)", email: email)
      }.not_to change(Discount, :count)

      expect(response).to have_http_status(:redirect)
      expect(destination.reload.discount_sum).to eq(0)
      expect(destination.remaining_cost).to eq(10_000)
    end

    it "keeps the registration and points at support when the discount can't be applied" do
      allow(Discount).to receive(:create!).and_raise(ActiveRecord::RecordInvalid.new(Discount.new))

      expect {
        post_with_code(code: "SAVE50", payment: "Credit card (now)")
      }.to change(EventRegistration, :count).by(1)

      registration = EventRegistration.last
      expect(registration.discount_sum).to eq(0)
      expect(response).to have_http_status(:redirect)
      expect(response.location).to include(registration_ticket_path(registration.slug))
      expect(flash[:alert]).to match(/contact support/i)
    end

    # A code that covers the whole cost leaves nothing to charge, so a
    # credit-card-now registration should land on the ticket, not a $0 checkout.
    it "skips Stripe checkout when the discount covers the whole cost" do
      event.update!(cost_cents: 2_500, discount_amount_cents: 2_500)

      post_with_code(code: "SAVE50", payment: "Credit card (now)")

      registration = EventRegistration.last
      expect(response).to have_http_status(:redirect)
      expect(response.location).to include(registration_ticket_path(registration.slug))
      expect(registration.remaining_cost).to eq(0)
      expect(registration.checkout_session_id).to be_nil
    end

    it "does not create a discount when event has no code" do
      event.update!(discount_code: nil, discount_amount_cents: nil)

      expect {
        post_with_code(code: "SAVE50")
      }.not_to change(Discount, :count)
    end

    it "shows the discounted cost on the form when the code matches" do
      get new_event_public_registration_path(event, discount_code: "SAVE50")

      expect(response.body).to include("Cost: $75")
      expect(response.body).not_to include("Cost: $100")
    end

    it "shows the full cost when the code is wrong" do
      get new_event_public_registration_path(event, discount_code: "WRONG")

      expect(response.body).to include("Cost: $100")
      expect(response.body).not_to include("Cost: $75")
    end

    it "shows $0 when the code covers the whole cost" do
      event.update!(discount_amount_cents: 10_000)

      get new_event_public_registration_path(event, discount_code: "SAVE50")

      expect(response.body).to include("Cost: $0")
    end

    it "shows the discounted fee in the details panel" do
      event.update!(autoshow_registration_details: true)

      get new_event_public_registration_path(event, discount_code: "SAVE50")

      expect(response.body).to include("$75")
      expect(response.body).not_to include("$100")
    end
  end

  describe "GET new hides already-answered answers_on_file fields" do
    let(:user) { create(:user, :with_person) }
    let(:person) { user.person }
    let!(:on_file_field) do
      create(:form_field, form: form, visibility: :answers_on_file, one_time: true,
             name: "Professional credentials", required: false)
    end

    before { sign_in user }

    it "hides an answers_on_file field the person already answered — no form-level flag required" do
      submission = create(:form_submission, person: person, form: form)
      create(:form_answer, form_submission: submission, form_field: on_file_field, submitted_answer: "LCSW")

      get new_event_public_registration_path(event)

      expect(response.body).not_to include("Professional credentials")
      # The always_ask control field still renders.
      expect(response.body).to include("Tell us why you'd like to attend")
    end

    it "still shows an answers_on_file field the person has not answered" do
      get new_event_public_registration_path(event)

      expect(response.body).to include("Professional credentials")
    end
  end
  describe "POST create submitted several times with the scholarship and CE forms on" do
    let(:scholarship_form) { create(:form, role: "scholarship") }
    let!(:scholarship_need) do
      create(:form_field, form: scholarship_form, answer_type: :free_form_input_paragraph,
             name: "Describe your need", required: false)
    end
    let(:ce_form) do
      FormBuilderService.new(name: "CE request", sections: %i[continuing_education], role: "continuing_education").call
    end

    %w[first_name last_name primary_email].each do |identifier|
      let!("#{identifier}_field".to_sym) do
        create(:form_field, form: form, field_identifier: identifier, name: identifier.humanize, required: false)
      end
    end

    before do
      EventForm.create!(event: event, form: scholarship_form, role: "scholarship")
      EventForm.create!(event: event, form: ce_form, role: "continuing_education")
    end

    def ce_fid(key)
      ce_form.form_fields.find_by!(field_identifier: key).id.to_s
    end

    def apply(ce_answer: "Yes", license_number: "42111", license_kind: "LCSW", email: "cy@example.com", need: "Our training budget was cut")
      post event_public_registration_path(event),
           params: {
             scholarship_requested: "true",
             public_registration: { Honeypot::FIELD_NAME => "", form_fields: {
               essay_field.id.to_s => "this answer has plenty of words",
               first_name_field.id.to_s => "Cy",
               last_name_field.id.to_s => "Reed",
               primary_email_field.id.to_s => email,
               scholarship_need.id.to_s => need,
               ce_fid("ce_credit_interest") => ce_answer,
               ce_fid("ce_license_number") => license_number,
               ce_fid("ce_license_kind") => license_kind
             } }
           }
    end

    def answer_in(submission, field_id)
      submission.form_answers.find_by(form_field_id: field_id)&.submitted_answer
    end

    it "keeps one event registration, CE registration, and license, and every submission of each form" do
      3.times { apply }

      expect(Person.count).to eq(1)
      expect(EventRegistration.count).to eq(1)
      expect(ContinuingEducationRegistration.count).to eq(1)
      expect(ProfessionalLicense.count).to eq(1)
      expect(FormSubmission.where(event: event).group(:role).count)
        .to eq("registration" => 3, "scholarship" => 3, "continuing_education" => 3)
    end

    it "updates the one CE registration's license when a reapplication gives a different number or email casing" do
      apply
      apply(license_number: "99999", email: "CY@Example.com")

      expect(response).to redirect_to(registration_ticket_path(EventRegistration.sole.slug))
      expect(EventRegistration.count).to eq(1)
      expect(ProfessionalLicense.sole).to have_attributes(number: "99999", kind: "LCSW")
      expect(ContinuingEducationRegistration.sole.professional_license).to eq(ProfessionalLicense.sole)
    end

    it "adds the CE registration to the existing event registration when only the reapplication asks for CE" do
      apply(ce_answer: "No")
      expect(ContinuingEducationRegistration.count).to eq(0)

      2.times { apply }

      expect(EventRegistration.count).to eq(1)
      expect(ContinuingEducationRegistration.count).to eq(1)
      expect(ProfessionalLicense.count).to eq(1)
    end

    it "keeps each application's CE and scholarship answers in its own submission" do
      apply
      apply(license_number: "99999", need: "Our grant ended")

      ce_submissions = FormSubmission.where(role: "continuing_education", event: event).order(:created_at, :id)
      expect(ce_submissions.map { |submission| answer_in(submission, ce_fid("ce_license_number")) }).to eq(%w[42111 99999])
      scholarship_submissions = FormSubmission.where(role: "scholarship", event: event).order(:created_at, :id)
      expect(scholarship_submissions.map { |submission| answer_in(submission, scholarship_need.id) })
        .to eq([ "Our training budget was cut", "Our grant ended" ])
    end

    it "keeps the license on file when a reapplication leaves its answers blank" do
      apply
      apply(license_number: "", license_kind: "")

      expect(ContinuingEducationRegistration.sole.professional_license).to have_attributes(number: "42111", kind: "LCSW")
    end

    it "fills in the placeholder license when a reapplication supplies the number left blank before" do
      apply(license_number: "", license_kind: "")
      apply

      expect(ContinuingEducationRegistration.count).to eq(1)
      expect(ProfessionalLicense.sole).to have_attributes(number: "42111", kind: "LCSW")
      expect(ContinuingEducationRegistration.sole.professional_license).to eq(ProfessionalLicense.sole)
    end

    it "shows the license answer in the application that sent it when a reapplication leaves it blank" do
      apply
      apply(license_number: "", license_kind: "")

      get event_public_registration_path(event, reg: EventRegistration.sole.slug)

      page = Nokogiri::HTML(response.body)
      expect(page.at_css("#continuing-education").text).not_to include("42111")
      expect(page.at_css("details").text).to include("42111")
    end

    it "leaves the license alone once the CE certificate is issued" do
      apply
      ContinuingEducationRegistration.sole.update!(certificate_sent_at: Time.current)

      apply(license_number: "99999")

      expect(ContinuingEducationRegistration.sole.professional_license.number).to eq("42111")
    end

    it "shows each application's CE and scholarship answers with the registration they came in with" do
      apply
      apply(license_number: "99999", need: "Our grant ended")

      get event_public_registration_path(event, reg: EventRegistration.sole.slug)

      page = Nokogiri::HTML(response.body)
      expect(page.at_css("#continuing-education").text).to include("99999")
      expect(page.at_css("#continuing-education").text).not_to include("42111")
      expect(page.at_css("#scholarship-application").text).to include("Our grant ended")
      expect(page.at_css("#scholarship-application").text).not_to include("Our training budget was cut")
      earlier = page.at_css("details")
      expect(earlier.at_css("summary").text).to include("+")
      expect(earlier.text).to include("42111", "Our training budget was cut")
    end

    context "when the registrant is signed in" do
      let(:user) { create(:user, :with_person) }

      before { sign_in user }

      it "keeps one event registration, CE registration, and license" do
        3.times { apply }

        expect(EventRegistration.count).to eq(1)
        expect(ContinuingEducationRegistration.count).to eq(1)
        expect(ProfessionalLicense.count).to eq(1)
      end
    end
  end
end
