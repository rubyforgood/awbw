require "rails_helper"

RSpec.describe "Forms", type: :request do
  let(:admin) { create(:user, super_user: true) }
  let(:user) { create(:user) }

  describe "GET /forms" do
    context "as admin" do
      before { sign_in admin }

      let(:frame_headers) { { "Turbo-Frame" => "forms_results" } }

      it "renders the index shell" do
        create(:form, :standalone, name: "My Form")
        get forms_path
        expect(response).to have_http_status(:success)
      end

      it "tops the admin-only card with the brand-navy admin strip, not the rainbow rule" do
        get forms_path
        expect(response.body).to include("var(--color-brand-navy-950),var(--color-brand-navy-800),var(--color-brand-navy-600)")
        expect(response.body).not_to include("var(--color-brand-green-700),var(--color-brand-orange-600)")
      end

      it "lists standalone forms in the results frame" do
        create(:form, :standalone, name: "My Form")
        get forms_path, headers: frame_headers
        expect(response).to have_http_status(:success)
        expect(response.body).to include("My Form")
      end

      it "shows the form role in the results frame" do
        create(:form, :standalone, name: "Returning Form", role: "reinstatement")
        get forms_path, headers: frame_headers
        expect(response.body).to include("Reinstatement")
      end

      it "filters the results frame by form role" do
        create(:form, :standalone, name: "Scholarship Form", role: "scholarship")
        create(:form, :standalone, name: "Reinstatement Form", role: "reinstatement")
        get forms_path(role: "scholarship"), headers: frame_headers
        expect(response.body).to include("Scholarship Form")
        expect(response.body).not_to include("Reinstatement Form")
      end

      it "counts role-less forms as general when filtering by general" do
        create(:form, :standalone, name: "Roleless Form", role: nil)
        create(:form, :standalone, name: "Reinstatement Form", role: "reinstatement")
        get forms_path(role: "general"), headers: frame_headers
        expect(response.body).to include("Roleless Form")
        expect(response.body).not_to include("Reinstatement Form")
      end

      it "filters the results frame by form name" do
        create(:form, :standalone, name: "Scholarship Form")
        create(:form, :standalone, name: "Reinstatement Form")
        get forms_path(name: "scholar"), headers: frame_headers
        expect(response.body).to include("Scholarship Form")
        expect(response.body).not_to include("Reinstatement Form")
      end

      it "keeps the name search on the sort links" do
        get forms_path(name: "scholar"), headers: frame_headers
        hrefs = Nokogiri::HTML(response.body).css("thead a").map { |link| link["href"] }
        expect(hrefs).to all(include("name=scholar"))
      end

      it "renders a small-screen card for each form, sorted by a strip that keeps the filters" do
        form = create(:form, :standalone, name: "Card Form")
        get forms_path(name: "card", role: "general"), headers: frame_headers
        doc = Nokogiri::HTML(response.body)
        card = doc.at_css(".lg\\:hidden #form_card_#{form.id}")
        expect(card.text).to include("Card Form")
        strip_hrefs = doc.css(".lg\\:hidden a[href*='sort=']").map { |link| link["href"] }
        expect(strip_hrefs).to be_present
        expect(strip_hrefs).to all(include("name=card", "role=general"))
      end

      it "ignores an unknown role filter" do
        create(:form, :standalone, name: "Reinstatement Form", role: "reinstatement")
        get forms_path(role: "bogus"), headers: frame_headers
        expect(response.body).to include("Reinstatement Form")
      end

      it "keeps the role filter on the sort links" do
        get forms_path(role: "scholarship"), headers: frame_headers
        hrefs = Nokogiri::HTML(response.body).css("thead a").map { |link| link["href"] }
        expect(hrefs).to all(include("role=scholarship"))
      end

      it "renders the role filter next to the new form button, with no name search box" do
        get forms_path(role: "scholarship")
        filters = Nokogiri::HTML(response.body).at_css("form[data-turbo-frame='forms_results']")
        expect(filters.at_css("input[name='name']")).to be_nil
        expect(filters.at_css("select[name='role'] option[selected]")["value"]).to eq("scholarship")
        expect(filters.at_css("select[name='role'] option[value='']").text).to eq("All form roles")
      end

      it "carries a name from the URL through a role change" do
        get forms_path(name: "scholar")
        name_input = Nokogiri::HTML(response.body).at_css("form[data-turbo-frame='forms_results'] input[name='name']")
        expect(name_input["type"]).to eq("hidden")
        expect(name_input["value"]).to eq("scholar")
      end

      it "lists owner-attached forms in an owned-forms section with an answers link" do
        builder = create(:form_builder, name: "Adult Workshop Log")
        create(:form, owner: builder, name: "Adult Workshop Log")
        get forms_path
        expect(response.body).to include("Owned forms")
        expect(response.body).to include("Report template")
        expect(response.body).to include(workshop_logs_path)
      end

      it "labels only the oldest form for each survey role as the default for new events" do
        default = create(:form, :standalone, name: "Day 1 Survey", role: "day_1_survey")
        copy = create(:form, :standalone, name: "DUPLICATE of Day 1 Survey", role: "day_1_survey")
        get forms_path, headers: frame_headers
        doc = Nokogiri::HTML(response.body)
        expect(doc.css("#form_#{default.id}").text).to include("Default for new events")
        expect(doc.css("#form_#{copy.id}").text).not_to include("Default for new events")
      end

      it "shows the public link for a published form" do
        create(:form, :standalone, name: "Volunteer", slug: "volunteer", published: true)
        get forms_path, headers: frame_headers
        expect(response.body).to include(public_form_path("volunteer"))
        expect(response.body).to include("/f/volunteer")
      end

      it "marks an event-connected unpublished form as an event form, not 'Not published'" do
        form = create(:form, :standalone, name: "Reg Form")
        EventForm.create!(form: form, event: create(:event), role: "registration")
        get forms_path, headers: frame_headers
        expect(response.body).to include("Event form")
      end

      it "shows only the event-form chip, not a public link, when a published form is connected to an event" do
        form = create(:form, :standalone, name: "Dual Form", slug: "dual", published: true)
        EventForm.create!(form: form, event: create(:event), role: "registration")
        get forms_path, headers: frame_headers
        expect(response.body).not_to include("/f/dual")
        expect(response.body).to include("Event form")
      end

      it "marks a standalone form with no events and no public link as not published" do
        create(:form, :standalone, name: "Orphan Form")
        get forms_path, headers: frame_headers
        expect(response.body).to include("Not published")
      end

      it "orders forms by name ascending by default" do
        create(:form, :standalone, name: "Zebra")
        create(:form, :standalone, name: "Alpha")
        get forms_path, headers: frame_headers
        expect(response.body.index("Alpha")).to be < response.body.index("Zebra")
      end

      it "sorts by name descending when requested" do
        create(:form, :standalone, name: "Zebra")
        create(:form, :standalone, name: "Alpha")
        get forms_path(sort: "name", direction: "desc"), headers: frame_headers
        expect(response.body.index("Zebra")).to be < response.body.index("Alpha")
      end

      it "has no Delete link" do
        create(:form, :standalone, name: "My Form")
        get forms_path, headers: frame_headers
        expect(response.body).not_to include(">Delete<")
      end

      it "links the form name to its editor, breaking out of the lazy frame" do
        form = create(:form, :standalone, name: "My Form")
        get forms_path, headers: frame_headers
        link = Nokogiri::HTML(response.body).css("a").find { |a| a.text.strip == "My Form" }
        expect(link&.[]("href")).to eq(edit_form_path(form))
        expect(link["data-turbo-frame"]).to eq("_top")
      end

      it "targets the top frame from the row action links so they navigate the whole page" do
        create(:form, :standalone, name: "My Form")
        get forms_path, headers: frame_headers
        doc = Nokogiri::HTML(response.body)
        %w[Results View Edit].each do |label|
          link = doc.css("a").find { |a| a.text.strip == label }
          expect(link&.[]("data-turbo-frame")).to eq("_top"), "expected #{label} link to target _top"
        end
      end
    end

    context "as regular user" do
      before { sign_in user }

      it "denies access" do
        get forms_path
        expect(response).to redirect_to(root_path)
      end
    end
  end

  describe "GET /forms/smart_form_settings" do
    context "as admin" do
      before { sign_in admin }

      it "documents an identifier alongside what it does" do
        get smart_form_settings_forms_path

        expect(response).to have_http_status(:success)
        expect(response.body).to include("Smart field settings")
        expect(response.body).to include("organization_name")
        expect(response.body).to include("Looked up against existing organizations by name, ignoring capitalization")
      end

      it "links the Other responses review queue phrase to that page" do
        get smart_form_settings_forms_path

        expect(response.body).to include(other_responses_path)
        expect(response.body).to match(/href="#{Regexp.escape(other_responses_path)}"[^>]*>Other responses review queue</)
      end

      it "lists the identifiers that only store an answer" do
        get smart_form_settings_forms_path

        expect(response.body).to include("referral_source")
        expect(response.body).to include("Smart fields that do nothing extra")
      end

      it "notes where the referral-source answer is surfaced" do
        get smart_form_settings_forms_path

        expect(response.body).to include("event roster")
        expect(response.body).to include("scholarship recipients")
        expect(response.body).to include("form results")
      end

      # Reached from a form editor, so it has to offer a way back to that editor
      # rather than dropping the admin on the generic forms list.
      it "links back to the form it was opened from" do
        form = create(:form, :standalone, name: "Reg form")

        get smart_form_settings_forms_path(form_id: form.id)

        expect(response.body).to include(edit_form_path(form))
        expect(response.body).to include("Back to Reg form")
      end

      it "offers no back link when it was not opened from a form" do
        get smart_form_settings_forms_path

        expect(response.body).not_to include("Back to")
      end

      # Opened in a new tab from a field's "What's this?" hint, so the back link
      # must anchor to that exact field's row, not just the editor.
      it "anchors the back link to the field it was opened from" do
        form = create(:form, :standalone, name: "Reg form")
        field = create(:form_field, form: form)

        get smart_form_settings_forms_path(form_id: form.id, field_id: field.id)

        expect(response.body).to include("#{edit_form_path(form)}#form_field_#{field.id}")
      end
    end

    context "as regular user" do
      before { sign_in user }

      it "denies access" do
        get smart_form_settings_forms_path

        expect(response).to redirect_to(root_path)
      end
    end
  end

  describe "GET /forms/new" do
    before { sign_in admin }

    it "shows section checkboxes" do
      get new_form_path
      expect(response).to have_http_status(:success)
      expect(response.body).to include("Person identifier")
      expect(response.body).to include("Scholarship")
    end

    it "lists each section's fields behind an expandable toggle" do
      get new_form_path
      expect(response.body).to include("Preferred first name")
      expect(response.body).to include("Confirm Email")
      expect(response.body).to include('data-controller="expandable-card"')
    end
  end

  describe "POST /forms" do
    before { sign_in admin }

    it "creates a form with selected sections" do
      post forms_path, params: {
        name: "Custom Form",
        sections: %w[person_identifier consent]
      }
      form = Form.last
      expect(form.name).to eq("Custom Form")
      expect(form.sections).to eq(%w[person_identifier consent])
      expect(response).to redirect_to(edit_sections_form_path(form))
    end

    it "defaults a blank role to general rather than creating a role-less form" do
      post forms_path, params: {
        name: "No role",
        role: "",
        sections: %w[person_identifier]
      }
      expect(Form.last.role).to eq("general")
    end

    it "keeps an explicitly selected role" do
      post forms_path, params: {
        name: "Scholarship",
        role: "scholarship",
        sections: %w[scholarship]
      }
      expect(Form.last.role).to eq("scholarship")
    end

    it "rejects when no sections selected" do
      post forms_path, params: { name: "Empty", sections: [] }
      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  describe "dashboard link on the form editor" do
    before { sign_in admin }

    let(:form) { create(:form, :standalone) }
    let(:event) { create(:event) }

    # Forms are shared across events, so the editor links back to the dashboard
    # of the event the admin came from, passed as event_id.
    context "when an event_id for a connected event is given" do
      before { create(:event_form, form: form, event: event) }

      it "links the dashboard button to that event on the questions editor" do
        get edit_form_path(form, event_id: event.id)
        expect(response.body).to include(dashboard_event_path(event))
      end

      it "links the dashboard button to that event on the sections editor" do
        get edit_sections_form_path(form, event_id: event.id)
        expect(response.body).to include(dashboard_event_path(event))
      end

      it "links Edit event to that event on the questions editor" do
        get edit_form_path(form, event_id: event.id)
        expect(response.body).to include(edit_event_path(event))
      end
    end

    context "when an event_id for an allowed survey is given" do
      let(:survey) { create(:form, role: "day_1_survey", slug: "eval-day-1", published: true) }
      let(:training) { create(:event, facilitator_training: true) }

      it "links back to the event and includes the event parameter in the Live at link" do
        get edit_form_path(survey, event_id: training.id)
        expect(response.body).to include(dashboard_event_path(training))
        expect(response.body).to include(public_form_url(survey.slug, event: training.id))
      end
    end

    it "ignores an event_id that is not connected to the form" do
      get edit_form_path(form, event_id: event.id)
      expect(response.body).not_to include(dashboard_event_path(event))
    end

    it "shows no dashboard link when the form spans multiple events and none is given" do
      create(:event_form, form: form, event: event)
      create(:event_form, form: form, event: create(:event))
      get edit_form_path(form)
      expect(response.body).not_to include("Dashboard")
    end

    it "offers the Preview subnav tab but no live-form link when no event is known" do
      get edit_form_path(form)
      expect(response.body).to include(">Preview<")
      expect(response.body).not_to include(">Live form<")
    end

    it "adds a Live form link to the registration page when the event is known" do
      create(:event_form, form: form, event: event)
      get edit_form_path(form, event_id: event.id)
      expect(response.body).to include(">Live form<")
      expect(response.body).to include(new_event_public_registration_path(event))
    end
  end

  describe "GET /forms/:id/edit" do
    before { sign_in admin }

    it "marks the default survey form as the one new events send" do
      form = create(:form, :standalone, name: "Day 1 Survey", role: "day_1_survey")
      get edit_form_path(form)
      expect(response.body).to include("Default for new events")
    end

    it "links a non-default survey form to the default new events send" do
      original = create(:form, :standalone, name: "Day 1 Survey", role: "day_1_survey")
      copy = create(:form, :standalone, name: "DUPLICATE of Day 1 Survey", role: "day_1_survey")
      get edit_form_path(copy)
      link = Nokogiri::HTML(response.body).css("a").find { |a| a.text.squish == "New events send Day 1 Survey" }
      expect(link&.[]("href")).to eq(edit_form_path(original))
      expect(response.body).not_to include("Default for new events")
    end

    it "shows form field editor" do
      form = FormBuilderService.new(name: "Test", sections: %i[person_identifier]).call
      get edit_form_path(form)
      expect(response).to have_http_status(:success)
      expect(response.body).to include("Preferred first name")
    end

    it "warns that a published form without identity questions turns away logged-out visitors" do
      form = create(:form, :standalone, slug: "no-identity", published: true)
      get edit_form_path(form)
      expect(response.body).to include("to accept submissions from people who aren't logged in")
    end

    it "offers the survey roles" do
      form = create(:form, :standalone, role: "general")
      get edit_form_path(form)
      values = Nokogiri::HTML(response.body).css("select[name='form[role]'] option").map { |option| option["value"] }
      expect(values).to include("day_1_survey", "day_2_survey", "post_event_survey", "recipient_survey")
    end

    it "reveals the fan-out panel and its help text on a choice field, hiding it on a free-form one" do
      form = create(:form, :standalone)
      choice = create(:form_field, form:, answer_type: :single_select_radio, name: "Was it clear for")
      free_form = create(:form_field, form:, answer_type: :free_form_input_paragraph, name: "Please elaborate.")

      get edit_form_path(form)
      doc = Nokogiri::HTML(response.body)

      fanout_panel = ->(field) {
        doc.at_css("#form_field_#{field.id}").css("details").find { |node| node.text.include?("Fan out per resource") }
      }

      expect(fanout_panel[choice]["class"]).not_to include("hidden")
      expect(fanout_panel[choice].text).to include("Write the question so the resource name fits at the end.")
      expect(fanout_panel[free_form]["class"]).to include("hidden")
    end

    it "shows the Duplicate form button posting to the copy action" do
      form = create(:form, :standalone, name: "Test")
      get edit_form_path(form)
      doc = Nokogiri::HTML(response.body)
      button = doc.css("a").find { |a| a.text.strip == "Duplicate form" }
      expect(button&.[]("href")).to eq(copy_form_path(form))
      expect(button["data-turbo-method"]).to eq("post")
    end

    it "renders the collapsible per-field options controls" do
      form = FormBuilderService.new(name: "Test", sections: %i[person_identifier]).call
      get edit_form_path(form)

      expect(response.body).to include('data-controller="field-options answer-options"')
      expect(response.body).to include("field-options#toggle")
      expect(response.body).to include("Only ask once")
      expect(response.body).to include("Min words")
    end

    it "renders the editable answer options for a multiple-choice field" do
      form = FormBuilderService.new(name: "Test", sections: %i[person_contact_info]).call
      get edit_form_path(form)

      expect(response.body).to include('data-controller="field-options answer-options"')
      expect(response.body).to include("answer-options#toggle")
      # The radio field's seeded options are rendered as editable inputs
      expect(response.body).to include("[option_name]")
      expect(response.body).to include("+ Add option")
    end

    it "renders the answer-options scaffolding on every field so a field switched to a choice type can gain options" do
      # person_identifier seeds only free-form fields (no multiple-choice).
      # The answer-options UI must still be present (hidden) so the type
      # dropdown can reveal it client-side — otherwise a field changed to
      # "Single select radio" saves with no options and shows nothing on the
      # public form.
      form = FormBuilderService.new(name: "Test", sections: %i[person_identifier]).call
      expect(form.form_fields.none?(&:selectable?)).to be(true)

      get edit_form_path(form)

      expect(response.body).to include("answer-options#typeChanged")
      expect(response.body).to include('data-answer-options-target="list"')
      expect(response.body).to include("+ Add option")
    end

    it "shows payment-method options as on/off checkboxes (not editable labels) without the admin override" do
      form = FormBuilderService.new(name: "Test", sections: %i[payment]).call
      payment_field = form.form_fields.find_by(field_identifier: "payment_method")
      expect(payment_field).to be_present

      get edit_form_path(form)

      # Each option is an on/off checkbox (a _destroy toggle)...
      FormBuilderService::PAYMENT_METHOD_OPTIONS.each do |option|
        expect(response.body).to include(option)
      end
      expect(response.body).to match(%r{<input type="checkbox"[^>]*\[_destroy\][^>]*value="0"})
      # ...with fixed labels as hidden fields, not editable inputs.
      expect(response.body).to include('value="Credit card (later)" type="hidden"')
      expect(response.body).to include("tied to payment processing")
    end

    it "shows the smart field name input without the admin override, with a link to the reference page" do
      form = FormBuilderService.new(name: "Test", sections: %i[person_identifier]).call

      get edit_form_path(form)

      expect(response.body).to include("Smart field")
      expect(response.body).to include("[field_identifier]")
      expect(response.body).to include(smart_form_settings_forms_path(form_id: form.id))
    end

    it "renders payment-method options as editable inputs with ?admin=true" do
      form = FormBuilderService.new(name: "Test", sections: %i[payment]).call

      get edit_form_path(form, admin: "true")

      expect(response.body).to include("[option_name]")
      expect(response.body).to include("+ Add option")
    end

    it "shows an option-source badge linking to the managed list for dynamic fields" do
      type = CategoryType.create!(name: "AgeRange", published: true)
      form = create(:form, :standalone)
      create(:form_field, form: form, answer_type: :single_select_radio,
             field_identifier: "primary_age_group", name: "Primary age group", status: :active)

      get edit_form_path(form)

      expect(response.body).to include("Options from")
      expect(response.body).to include("Age range categories")
      expect(response.body).to include(categories_path(category_type_id: type.id))
      # The per-field options editor is not offered for centrally-managed options
      expect(response.body).not_to match(/primary_age_group.{0,400}\+ Add option/m)
    end

    it "renders the expand/collapse all toggle" do
      form = FormBuilderService.new(name: "Test", sections: %i[person_identifier]).call
      get edit_form_path(form)

      expect(response.body).to include('data-controller="expand-all"')
      expect(response.body).to include("Expand all")
    end

    it "warns that a published form not set to anonymous needs name and email questions" do
      form = create(:form, :standalone, slug: "volunteer", published: true)
      get edit_form_path(form)
      expect(response.body).to include("needs first name, last name, and email questions")
    end

    it "skips the warning for a form only delivered through callouts, which know the registrant" do
      form = create(:form, :standalone)
      get edit_form_path(form)
      expect(response.body).not_to include("needs first name, last name, and email questions")
    end

    it "drops the warning once the form is anonymous" do
      form = create(:form, :standalone, slug: "volunteer", published: true, anonymous: true)
      get edit_form_path(form)
      expect(response.body).not_to include("needs first name, last name, and email questions")
    end

    it "offers the anonymous setting in form settings" do
      form = create(:form, :standalone)
      get edit_form_path(form)
      expect(response.body).to include('name="form[anonymous]"')
    end

    it "offers the anonymous setting on an event-connected form too, since callouts deliver it" do
      form = create(:form, :standalone)
      EventForm.create!(form:, event: create(:event), role: "registration")
      get edit_form_path(form)
      expect(response.body).to include('name="form[anonymous]"')
    end

    it "offers the public-link section for a standalone form with no events" do
      form = create(:form, :standalone)
      get edit_form_path(form)
      expect(response.body).to include("Publish this form at a public link")
    end

    it "hides the public-link section for a form connected to an event" do
      form = create(:form, :standalone, slug: "reg")
      create(:event_form, form: form, event: create(:event))
      get edit_form_path(form)
      expect(response.body).not_to include("Publish this form at a public link")
      expect(response.body).to include("filled out through their event")
    end

    it "renders the form header section with a textarea for HTML" do
      form = create(:form, :standalone, header: "<strong>Welcome</strong>")
      get edit_form_path(form)

      expect(response.body).to include("Form header")
      expect(response.body).to include('name="form[header]"')
      # The raw HTML is escaped inside the textarea so admins edit the markup.
      expect(response.body).to include("&lt;strong&gt;Welcome&lt;/strong&gt;")
    end

    it "edits field and header names in textareas" do
      form = FormBuilderService.new(name: "Test", sections: %i[person_contact_info]).call
      get edit_form_path(form)

      expect(response.body).to include("<textarea")
    end

    it "renders an editable subtext field for a section header" do
      form = create(:form, :standalone)
      create(:form_field, form: form, answer_type: :group_header, name: "Contact info")

      get edit_form_path(form)

      expect(response.body).to include("[subtitle]")
    end

    it "warns that the Other option is hidden on a dropdown field" do
      form = create(:form, :standalone)
      field = create(:form_field, form: form, answer_type: :single_select_dropdown, name: "Favorite color")
      [ "Red", "Other" ].each_with_index do |name, i|
        option = create(:answer_option, name: name, position: i)
        create(:form_field_answer_option, form_field: field, answer_option: option)
      end

      get edit_form_path(form)

      expect(response.body).to include("The \"Other\" option is hidden on dropdown fields")
    end

    it "warns when a dynamic (category-backed) dropdown sources an Other option" do
      category_type = create(:category_type, name: "AgeRange")
      create(:category, :published, category_type: category_type, name: "3-5")
      create(:category, :published, category_type: category_type, name: "Other")
      form = create(:form, :standalone)
      create(:form_field, form: form, answer_type: :single_select_dropdown,
             field_identifier: "primary_age_group", name: "Primary Age Group(s) Served")

      get edit_form_path(form)

      expect(response.body).to include("The \"Other\" option is hidden on dropdown fields")
    end

    it "does not warn about Other on a dropdown field without an Other option" do
      form = create(:form, :standalone)
      field = create(:form_field, form: form, answer_type: :single_select_dropdown, name: "Favorite color")
      option = create(:answer_option, name: "Red", position: 0)
      create(:form_field_answer_option, form_field: field, answer_option: option)

      get edit_form_path(form)

      expect(response.body).not_to include("The \"Other\" option is hidden on dropdown fields")
    end
  end

  describe "GET /forms/:id (preview)" do
    before { sign_in admin }

    it "links Edit event to the sole connected event" do
      form = create(:form, :standalone)
      event = create(:event)
      create(:event_form, form: form, event: event)

      get form_path(form)

      expect(response.body).to include(edit_event_path(event))
    end

    it "shows no Edit event link when the form has no connected event" do
      form = create(:form, :standalone)
      get form_path(form)
      expect(response.body).not_to include("Edit event")
    end

    it "shows no Edit event link when the form spans multiple events and none is given" do
      form = create(:form, :standalone)
      create(:event_form, form: form, event: create(:event))
      create(:event_form, form: form, event: create(:event))
      get form_path(form)
      expect(response.body).not_to include("Edit event")
    end

    it "links Edit event to the event given by param even when the form has several" do
      form = create(:form, :standalone)
      event = create(:event)
      create(:event_form, form: form, event: event)
      create(:event_form, form: form, event: create(:event))
      get form_path(form, event_id: event.id)
      expect(response.body).to include(edit_event_path(event))
    end

    it "renders header and field-label HTML unescaped" do
      form = create(:form, :standalone)
      create(:form_field, form: form, answer_type: :group_header, name: "<strong>Section</strong>")
      create(:form_field, form: form, answer_type: :free_form_input_one_line, name: "<em>Your name</em>", required: false)

      get form_path(form)

      expect(response).to have_http_status(:success)
      expect(response.body).to include("<strong>Section</strong>")
      expect(response.body).to include("<em>Your name</em>")
    end

    it "warns that the Other option is hidden on a dropdown field" do
      form = create(:form, :standalone)
      field = create(:form_field, form: form, answer_type: :single_select_dropdown, name: "Favorite color")
      [ "Red", "Other" ].each_with_index do |name, i|
        option = create(:answer_option, name: name, position: i)
        create(:form_field_answer_option, form_field: field, answer_option: option)
      end

      get form_path(form)

      expect(response.body).to include("The \"Other\" option is hidden on dropdown fields")
    end

    it "renders a section header's subtext under the heading" do
      form = create(:form, :standalone)
      create(:form_field, form: form, answer_type: :group_header, name: "Contact info", subtitle: "Tell us how to reach you")

      get form_path(form)

      expect(response).to have_http_status(:success)
      expect(response.body).to include("Tell us how to reach you")
    end

    it "renders a field's subtitle as sanitized HTML under the label" do
      form = create(:form, :standalone)
      create(:form_field, form: form, name: "Email", subtitle: %(We'll <strong>never</strong> share it))

      get form_path(form)

      expect(response).to have_http_status(:success)
      expect(response.body).to include("We'll <strong>never</strong> share it")
    end

    it "renders a field's hint text as sanitized HTML below the input" do
      form = create(:form, :standalone)
      create(:form_field, form: form, name: "Phone", hint_text: %(Include your <em>area code</em>))

      get form_path(form)

      expect(response).to have_http_status(:success)
      expect(response.body).to include("Include your <em>area code</em>")
    end

    it "renders a subtitle's list markup in a div wrapper, never inside a <p> (invalid nesting)" do
      form = create(:form, :standalone)
      create(:form_field, form: form, answer_type: :group_header, name: "Materials",
             subtitle: "<ul><li>Bring glue</li></ul>")

      get form_path(form)

      expect(response.body).to include("<li>Bring glue</li>")
      expect(response.body).not_to match(%r{<p[^>]*rich-label[^>]*>\s*<ul})
    end

    it "strips block markup from a section-header name, which can't hold it inside the <h3>" do
      form = create(:form, :standalone)
      create(:form_field, form: form, answer_type: :group_header, name: "<ul><li>Stripped</li></ul>Contact info")

      get form_path(form)

      expect(response.body).to include("Contact info")
      expect(response.body).not_to include("<li>Stripped</li>")
    end

    it "renders the form header HTML under the title" do
      form = create(:form, :standalone, header: %(<strong>Welcome</strong> — <a href="https://awbw.org">learn more</a>))

      get form_path(form)

      expect(response).to have_http_status(:success)
      expect(response.body).to include("<strong>Welcome</strong>")
      expect(response.body).to include(%(<a href="https://awbw.org">learn more</a>))
    end

    it "labels the preview header with the form role and a Preview badge" do
      form = create(:form, :standalone, name: "Summer Camp", role: "registration")

      get form_path(form)

      expect(response).to have_http_status(:success)
      expect(response.body).to include("Summer Camp")
      expect(response.body).to include("Registration form")
      expect(response.body).to include("Preview")
    end

    it "links a dynamic field's options to the managed list" do
      type = CategoryType.create!(name: "AgeRange", published: true)
      form = create(:form, :standalone)
      create(:form_field, form: form, answer_type: :single_select_radio,
             field_identifier: "primary_age_group", name: "Primary age group", status: :active)

      get form_path(form)

      expect(response).to have_http_status(:success)
      expect(response.body).to include("Options from")
      expect(response.body).to include("Age range categories")
      expect(response.body).to include(categories_path(category_type_id: type.id))
    end
  end

  describe "PATCH /forms/:id" do
    before { sign_in admin }

    it "updates form name" do
      form = create(:form, :standalone, name: "Old Name")
      patch form_path(form), params: { form: { name: "New Name" } }
      expect(form.reload.name).to eq("New Name")
      expect(response).to redirect_to(edit_form_path(form))
    end

    it "turns on anonymous responses" do
      form = create(:form, :standalone, role: "post_event_survey")
      patch form_path(form), params: { form: { anonymous: "1" } }
      expect(form.reload.anonymous?).to be(true)
      expect(response).to redirect_to(edit_form_path(form))
    end

    it "refuses anonymous responses on a form processed against a person" do
      form = create(:form, :standalone, role: "registration")
      patch form_path(form), params: { form: { anonymous: "1" } }
      expect(form.reload.anonymous?).to be(false)
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "updates the form header HTML" do
      form = create(:form, :standalone)
      patch form_path(form), params: { form: { header: "<strong>Read carefully</strong>" } }
      expect(form.reload.header).to eq("<strong>Read carefully</strong>")
      expect(response).to redirect_to(edit_form_path(form))
    end

    it "saves the subtext for a section header" do
      form = create(:form, :standalone)
      header = create(:form_field, form: form, answer_type: :group_header, name: "Contact info")
      patch form_path(form), params: {
        form: { form_fields_attributes: { "0" => { id: header.id, subtitle: "Tell us how to reach you" } } }
      }
      expect(header.reload.subtitle).to eq("Tell us how to reach you")
      expect(response).to redirect_to(edit_form_path(form))
    end

    it "saves the hint text for a field" do
      form = create(:form, :standalone)
      field = create(:form_field, form: form, name: "Phone")
      patch form_path(form), params: {
        form: { form_fields_attributes: { "0" => { id: field.id, hint_text: "Include your area code" } } }
      }
      expect(field.reload.hint_text).to eq("Include your area code")
      expect(response).to redirect_to(edit_form_path(form))
    end

    it "saves the field_identifier for a field" do
      form = create(:form, :standalone)
      field = create(:form_field, form: form, name: "Pick a payment method")
      create(:form_field_answer_option, form_field: field, answer_option: create(:answer_option, name: "Check"))
      patch form_path(form), params: {
        form: { form_fields_attributes: { "0" => { id: field.id, field_identifier: "payment_method" } } }
      }
      expect(field.reload.field_identifier).to eq("payment_method")
      expect(response).to redirect_to(edit_form_path(form))
    end

    it "appends a newly added field to the bottom of the list, not the top" do
      form = create(:form, :standalone)
      first = create(:form_field, form: form, name: "First", position: 1)
      second = create(:form_field, form: form, name: "Second", position: 2)

      patch form_path(form), params: {
        form: { form_fields_attributes: { "0" => { name: "Brand new", answer_type: "free_form_input_one_line" } } }
      }
      expect(response).to redirect_to(edit_form_path(form))

      new_field = form.form_fields.find_by(name: "Brand new")
      expect(new_field.position).to be > second.position
      ordered = form.form_fields.reorder(position: :asc).pluck(:name)
      expect(ordered).to eq([ first.name, second.name, "Brand new" ])
    end

    it "saves a long, multi-sentence question name" do
      form = create(:form, :standalone)
      long_name = "AWBW workshops are used in a variety of ways. " * 8
      patch form_path(form), params: {
        form: { form_fields_attributes: { "0" => { name: long_name, answer_type: "free_form_input_paragraph" } } }
      }
      expect(response).to redirect_to(edit_form_path(form))
      expect(form.form_fields.where(name: long_name)).to exist
    end

    it "renders a validation error instead of 500 when a name is too long" do
      form = create(:form, :standalone)
      patch form_path(form), params: {
        form: { form_fields_attributes: { "0" => { name: "x" * 2001, answer_type: "free_form_input_one_line" } } }
      }
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("too long")
    end

    context "when one question is over a length limit" do
      let(:form) { create(:form, :standalone) }
      let!(:untouched) { create(:form_field, form:, name: "How was the training?", position: 1) }
      let!(:choice) { create(:form_field, form:, name: "Rate the facilitator", answer_type: :single_select_radio, position: 2) }
      let(:long_option) { "Strongly agree, and here is why. " * 70 }

      def submit_edits(choice_attrs)
        patch form_path(form), params: {
          form: { form_fields_attributes: {
            "0" => { id: untouched.id, name: "How was Training Day 1?" },
            "1" => { id: choice.id }.merge(choice_attrs),
            "2" => { name: "What will you use first?", answer_type: "free_form_input_paragraph" }
          } }
        }
      end

      it "rejects an over-long answer option with an error instead of crashing" do
        expect {
          submit_edits(form_field_answer_options_attributes: { "0" => { option_name: long_option } })
        }.not_to change(AnswerOption, :count)

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.body).to include("is too long (#{long_option.strip.length.to_fs(:delimited)} characters; the limit is 2,000)")
        expect(choice.reload.form_field_answer_options).to be_empty
      end

      it "names the question that is over the limit" do
        submit_edits(form_field_answer_options_attributes: { "0" => { option_name: long_option } })

        summary = Nokogiri::HTML(response.body).at_css("[data-form-errors]").text
        expect(summary).to include("Question 2")
        expect(summary).to include("Rate the facilitator")
        expect(summary).not_to include("How was Training Day 1?")
      end

      it "keeps every unsaved edit on the page so one fix saves them all" do
        submit_edits(name: "x" * 2001)

        doc = Nokogiri::HTML(response.body)
        names = doc.css("textarea[name$='[name]']").map(&:text).map(&:strip)
        expect(names).to include("How was Training Day 1?", "x" * 2001, "What will you use first?")
        expect(untouched.reload.name).to eq("How was the training?")
      end

      it "shows each length limit as placeholder text" do
        create(:form_field, form:, name: "Day 1", answer_type: :group_header, position: 0)
        get edit_form_path(form)

        expect(response.body).to include("Form name (255 char max)", "Question text (2,000 char max)", "Option text (2,000 char max)", "Subtitle (10,000 char max)")
      end

      it "opens the over-long question's settings so the error is visible" do
        submit_edits(form_field_answer_options_attributes: { "0" => { option_name: long_option } })

        row = Nokogiri::HTML(response.body).at_css("#form_field_#{choice.id}")
        expect(row["data-field-errors"]).not_to be_nil
        expect(row.at_css("[data-field-options-expanded-value='true']")).to be_present
        expect(row.at_css("input[value='#{long_option.strip}']")).to be_present
      end
    end

    it "renames a multiple-choice field's answer option without renaming the shared option" do
      form = FormBuilderService.new(name: "Test", sections: %i[marketing]).call
      field = form.form_fields.find_by(field_identifier: "interested_in_more")
      join = field.form_field_answer_options.joins(:answer_option).find_by(answer_options: { name: "Yes" })

      patch form_path(form), params: {
        form: { form_fields_attributes: { "0" => {
          id: field.id, name: field.name, answer_type: field.answer_type,
          form_field_answer_options_attributes: { "0" => { id: join.id, option_name: "Absolutely" } }
        } } }
      }

      expect(response).to redirect_to(edit_form_path(form))
      expect(join.reload.answer_option.name).to eq("Absolutely")
      expect(field.reload.answer_options.map(&:name)).to include("Absolutely")
    end

    it "adds a new answer option to a multiple-choice field" do
      form = FormBuilderService.new(name: "Test", sections: %i[marketing]).call
      field = form.form_fields.find_by(field_identifier: "interested_in_more")

      expect {
        patch form_path(form), params: {
          form: { form_fields_attributes: { "0" => {
            id: field.id, name: field.name, answer_type: field.answer_type,
            form_field_answer_options_attributes: { "0" => { option_name: "Maybe" } }
          } } }
        }
      }.to change { field.reload.form_field_answer_options.count }.by(1)

      expect(field.answer_options.map(&:name)).to include("Maybe")
    end

    it "ignores a blank new answer option" do
      form = FormBuilderService.new(name: "Test", sections: %i[marketing]).call
      field = form.form_fields.find_by(field_identifier: "interested_in_more")

      expect {
        patch form_path(form), params: {
          form: { form_fields_attributes: { "0" => {
            id: field.id, name: field.name, answer_type: field.answer_type,
            form_field_answer_options_attributes: { "0" => { option_name: "" } }
          } } }
        }
      }.not_to change { field.reload.form_field_answer_options.count }
    end

    it "removes an answer option from a multiple-choice field" do
      form = FormBuilderService.new(name: "Test", sections: %i[marketing]).call
      field = form.form_fields.find_by(field_identifier: "interested_in_more")
      join = field.form_field_answer_options.joins(:answer_option).find_by(answer_options: { name: "No" })

      expect {
        patch form_path(form), params: {
          form: { form_fields_attributes: { "0" => {
            id: field.id, name: field.name, answer_type: field.answer_type,
            form_field_answer_options_attributes: { "0" => { id: join.id, option_name: "No", _destroy: "1" } }
          } } }
        }
      }.to change { field.reload.form_field_answer_options.count }.by(-1)

      expect(field.answer_options.map(&:name)).not_to include("No")
    end

    it "turns off a payment method when its checkbox is unchecked" do
      form = FormBuilderService.new(name: "Test", sections: %i[payment]).call
      field = form.form_fields.find_by(field_identifier: "payment_method")
      later = field.answer_option_join_for("Credit card (later)")
      expect(later).to be_present

      patch form_path(form), params: {
        form: { form_fields_attributes: { "0" => {
          id: field.id, name: field.name, answer_type: field.answer_type,
          form_field_answer_options_attributes: {
            "0" => { id: later.id, option_name: "Credit card (later)", _destroy: "1" }
          }
        } } }
      }

      expect(field.reload.answer_options.map(&:name)).to contain_exactly("Credit card (now)", "Check")
    end

    it "turns a payment method back on when its checkbox is checked" do
      form = FormBuilderService.new(name: "Test", sections: %i[payment]).call
      field = form.form_fields.find_by(field_identifier: "payment_method")
      field.answer_option_join_for("Credit card (later)").destroy
      expect(field.reload.answer_options.map(&:name)).not_to include("Credit card (later)")

      patch form_path(form), params: {
        form: { form_fields_attributes: { "0" => {
          id: field.id, name: field.name, answer_type: field.answer_type,
          form_field_answer_options_attributes: {
            "0" => { option_name: "Credit card (later)", _destroy: "0" }
          }
        } } }
      }

      expect(field.reload.answer_options.map(&:name)).to include("Credit card (later)")
    end

    it "rejects unchecking every payment method, leaving the options intact" do
      form = FormBuilderService.new(name: "Test", sections: %i[payment]).call
      field = form.form_fields.find_by(field_identifier: "payment_method")
      option_attrs = FormBuilderService::PAYMENT_METHOD_OPTIONS.each_with_index.to_h do |label, i|
        [ i.to_s, { id: field.answer_option_join_for(label).id, option_name: label, _destroy: "1" } ]
      end

      patch form_path(form), params: {
        form: { form_fields_attributes: { "0" => {
          id: field.id, name: field.name, answer_type: field.answer_type,
          form_field_answer_options_attributes: option_attrs
        } } }
      }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("must offer at least one option")
      expect(field.reload.answer_options.count).to eq(3)
    end

    it "links a resource to a field, making it a per-resource question" do
      form = create(:form, :standalone)
      field = create(:form_field, form:, answer_type: :single_select_radio, name: "Was it clear for")
      resource = create(:resource, title: "Touchstone Journey")

      expect {
        patch form_path(form), params: {
          form: { form_fields_attributes: { "0" => {
            id: field.id, name: field.name, answer_type: field.answer_type,
            form_field_resources_attributes: { "0" => { resource_id: resource.id } }
          } } }
        }
      }.to change { field.reload.form_field_resources.count }.by(1)

      expect(field.per_resource?).to be(true)
      expect(field.resources).to include(resource)
    end

    it "saves the per-field width, minimum word count, and maximum character count" do
      form = create(:form, :standalone)
      patch form_path(form), params: {
        form: { form_fields_attributes: { "0" => {
          name: "Essay", answer_type: "free_form_input_paragraph", width: "half", min_words: "25", max_characters: "500"
        } } }
      }
      expect(response).to redirect_to(edit_form_path(form))
      field = form.form_fields.find_by(name: "Essay")
      expect(field.width).to eq("half")
      expect(field.min_words).to eq(25)
      expect(field.max_characters).to eq(500)
    end
  end

  describe "DELETE /forms/:id" do
    before { sign_in admin }

    it "destroys the form" do
      form = create(:form, :standalone, name: "Doomed")
      expect { delete form_path(form) }.to change(Form, :count).by(-1)
      expect(response).to redirect_to(forms_path)
    end
  end

  describe "POST /forms/:id/copy" do
    context "as admin" do
      before { sign_in admin }

      it "creates a full copy named \"DUPLICATE of [name]\" and redirects to its editor" do
        form = create(:form, :standalone, name: "Volunteer")
        create(:form_field, form: form, name: "First name")

        expect { post copy_form_path(form) }.to change(Form, :count).by(1)

        copy = Form.find_by(name: "DUPLICATE of Volunteer")
        expect(copy.name).to eq("DUPLICATE of Volunteer")
        expect(copy.form_fields.map(&:name)).to eq([ "First name" ])
        expect(response).to redirect_to(edit_form_path(copy))
      end
    end

    context "as a non-admin" do
      before { sign_in user }

      it "denies access and copies nothing" do
        form = create(:form, :standalone)
        expect { post copy_form_path(form) }.not_to change(Form, :count)
        expect(response).to redirect_to(root_path)
      end
    end
  end

  describe "GET /forms/:id" do
    before { sign_in admin }

    it "shows form preview" do
      form = FormBuilderService.new(name: "Preview", sections: %i[person_identifier]).call
      get form_path(form)
      expect(response).to have_http_status(:success)
      expect(response.body).to include("Preferred first name")
    end

    it "shows every field including conditional ones, without applying the conditional logic" do
      form = create(:form, :standalone)
      create(:form_field, form: form, name: "Always Field", visibility: :always_ask)
      create(:form_field, form: form, name: "Hidden When Logged In", visibility: :logged_out_only)

      get form_path(form)

      expect(response).to have_http_status(:success)
      expect(response.body).to include("Always Field")
      expect(response.body).to include("Hidden When Logged In")
    end

    it "highlights fields that are not always asked" do
      form = create(:form, :standalone)
      create(:form_field, form: form, name: "On File Field", visibility: :answers_on_file)

      get form_path(form)

      expect(response.body).to include("Answers on file")
    end
  end

  describe "GET /forms/:id/results" do
    context "as admin" do
      before { sign_in admin }

      it "renders the results page with the aggregated select answers and text responses" do
        form = create(:form, :standalone, name: "Survey")
        color = create(:form_field, form: form, name: "Favorite color", answer_type: :single_select_radio)
        thoughts = create(:form_field, form: form, name: "Any thoughts", answer_type: :free_form_input_paragraph)

        blue = create(:form_submission, form: form)
        create(:form_answer, form_submission: blue, form_field: color, submitted_answer: "Blue")
        create(:form_answer, form_submission: blue, form_field: thoughts, submitted_answer: "Loved it")

        red = create(:form_submission, form: form)
        create(:form_answer, form_submission: red, form_field: color, submitted_answer: "Red")

        get results_form_path(form)

        expect(response).to have_http_status(:success)
        expect(response.body).to include("Favorite color")
        expect(response.body).to include("Any thoughts")
        expect(response.body).to include("Loved it")
      end

      it "summarizes a number question with average, total, and responses" do
        form = create(:form, :standalone, name: "Survey")
        served = create(:form_field, form: form, name: "Adults served",
                        answer_type: :free_form_input_one_line, input_type: :number_integer)
        [ "20", "40", "60" ].each do |value|
          submission = create(:form_submission, form: form)
          create(:form_answer, form_submission: submission, form_field: served, submitted_answer: value)
        end

        get results_form_path(form)

        expect(response).to have_http_status(:success)
        expect(response.body).to include("Adults served")
        expect(response.body).to include("Average")
        expect(response.body).to include("Total")
        expect(response.body).to include("120")
      end

      it "gives each per-resource copy of a fanned-out question its own card and drill-downs" do
        form = create(:form, :standalone, name: "Survey")
        clarity = create(:form_field, form: form, name: "How clear was", answer_type: :single_select_radio)
        collage = create(:resource, title: "Collage")
        masks = create(:resource, title: "Masks")
        create(:form_field_resource, form_field: clarity, resource: collage)
        create(:form_field_resource, form_field: clarity, resource: masks)
        create(:form_answer, form_submission: create(:form_submission, form: form), form_field: nil,
               question_name_when_answered: "How clear was Masks", submitted_answer: "Very clear")

        get results_form_path(form)

        doc = Nokogiri::HTML(response.body)
        masks_card = doc.at_css("#form-question-#{clarity.id}-how-clear-was-masks")
        expect(doc.at_css("#form-question-#{clarity.id}-how-clear-was-collage").text).to include("How clear was Collage")
        expect(masks_card.text).to include("Very clear")
        hrefs = masks_card.css("a").map { |a| a["href"] }
        expect(hrefs).to include(a_string_including("question=How+clear+was+Masks"))
      end

      it "shows an empty state when the form has no submissions" do
        form = create(:form, :standalone, name: "Untouched")
        get results_form_path(form)
        expect(response.body).to include("No submissions to this form yet")
      end

      it "shows the shared page subnav linking to the form's sibling pages" do
        form = create(:form, :standalone, name: "Survey")
        get results_form_path(form)
        doc = Nokogiri::HTML(response.body)
        nav = doc.at_css("nav[aria-label='Form pages']")
        expect(nav).to be_present
        hrefs = nav.css("a").map { |a| a["href"] }
        expect(hrefs).to include(
          form_path(form), edit_form_path(form), edit_sections_form_path(form)
        )
        expect(hrefs.any? { |h| h.start_with?(form_submissions_path) }).to be(true)
        expect(hrefs).not_to include(copy_form_path(form))
        active = nav.at_css("[aria-current='page']")
        expect(active&.text&.strip).to eq("Results")
      end

      it "does not show the Duplicate form button on the results page" do
        form = create(:form, :standalone, name: "Survey")
        get results_form_path(form)
        expect(response.body).not_to include("Duplicate form")
      end

      it "shows an event filter for a form with submissions from more than one event" do
        form = create(:form)
        spring = create(:event, title: "Spring Cohort")
        fall = create(:event, title: "Fall Cohort")
        create(:event_form, form: form, event: spring, role: "registration")
        create(:event_form, form: form, event: fall, role: "registration")
        create(:form_submission, form: form, event: spring)
        create(:form_submission, form: form, event: fall)

        get results_form_path(form)

        doc = Nokogiri::HTML(response.body)
        select = doc.at_css("select#event_id")
        expect(select).to be_present
        expect(select.text).to include("Spring Cohort")
        expect(select.text).to include("Fall Cohort")
      end

      it "omits the event filter for a form with no connected events" do
        form = create(:form, :standalone)
        get results_form_path(form)
        expect(Nokogiri::HTML(response.body).at_css("select#event_id")).to be_nil
      end

      it "omits the event filter for a form whose submissions all come from one event" do
        form = create(:form)
        event = create(:event)
        create(:event_form, form: form, event: event, role: "registration")
        create(:form_submission, form: form, event: event)
        get results_form_path(form)
        expect(Nokogiri::HTML(response.body).at_css("select#event_id")).to be_nil
      end

      it "filters by organization, not by person" do
        form = create(:form, :standalone)
        create(:form_submission, form: form)

        get results_form_path(form)

        doc = Nokogiri::HTML(response.body)
        expect(doc.at_css("select#organization_id")).to be_present
        expect(doc.at_css("select#person_id")).to be_nil
      end

      it "renders the results filters as question, event, organization, submitted from, submitted to" do
        form = create(:form)
        registration_event = create(:event)
        ce_event = create(:event)
        create(:event_form, form: form, event: registration_event, role: "registration")
        create(:event_form, form: form, event: ce_event, role: "continuing_education")
        create(:form_field, form: form, name: "Color", answer_type: :single_select_radio)
        create(:form_submission, form: form, event: registration_event)
        create(:form_submission, form: form, event: ce_event)

        get results_form_path(form)

        doc = Nokogiri::HTML(response.body)
        ids = doc.css("form label").map { |l| l["for"] }.compact
        ids &= %w[question event_id organization_id start_date end_date]
        expect(ids).to eq(%w[question event_id organization_id start_date end_date])
      end

      it "offers a clear-filters control that drops back to the unfiltered rollup" do
        form = create(:form, :standalone)
        create(:form_submission, form: form)

        get results_form_path(form, organization_id: create(:organization).id)

        doc = Nokogiri::HTML(response.body)
        clear = doc.css("a").find { |a| a.text.strip == "Clear filters" }
        expect(clear).to be_present
        expect(clear["href"]).to eq(results_form_path(form))
      end

      it "narrows the rollup to submissions in the selected date range" do
        form = create(:form, :standalone)
        color = create(:form_field, form: form, name: "Favorite color", answer_type: :single_select_radio)
        create(:form_answer, form_submission: create(:form_submission, form: form, created_at: Date.new(2026, 1, 10)),
                             form_field: color, submitted_answer: "Old")
        create(:form_answer, form_submission: create(:form_submission, form: form, created_at: Date.new(2026, 6, 10)),
                             form_field: color, submitted_answer: "New")

        get results_form_path(form, start_date: "2026-05-01", end_date: "2026-07-01")

        expect(response.body).to include("New")
        expect(response.body).not_to include("Old")
      end

      it "narrows the rollup to the selected organization's submissions" do
        form = create(:form)
        event = create(:event)
        org = create(:organization)
        create(:event_form, form: form, event: event, role: "registration")
        color = create(:form_field, form: form, name: "Favorite color", answer_type: :single_select_radio)
        linked = create(:form_submission, form: form, event: event)
        linked.link_organization!(org.id)
        create(:form_answer, form_submission: linked, form_field: color, submitted_answer: "Blue")
        create(:form_answer, form_submission: create(:form_submission, form: form, event: event),
                             form_field: color, submitted_answer: "Red")

        get results_form_path(form, organization_id: org.id)

        expect(response.body).to include("Blue")
        expect(response.body).not_to include("Red")
      end

      it "narrows the rollup to the selected event's submissions" do
        form = create(:form)
        event = create(:event)
        other_event = create(:event)
        create(:event_form, form: form, event: event, role: "registration")
        color = create(:form_field, form: form, name: "Favorite color", answer_type: :single_select_radio)
        create(:form_answer, form_submission: create(:form_submission, form: form, event: event),
                             form_field: color, submitted_answer: "Blue")
        create(:form_answer, form_submission: create(:form_submission, form: form, event: other_event),
                             form_field: color, submitted_answer: "Red")

        get results_form_path(form, event_id: event.id)

        expect(response.body).to include("Blue")
        expect(response.body).not_to include("Red")
      end

      # A standalone survey has no event_forms rows at all: its submissions are
      # the only thing that says which events it covers.
      it "narrows a standalone survey's rollup to an event its submissions carry" do
        survey = create(:form, :standalone, role: "day_1_survey", slug: "eval-day-1", published: true)
        training = create(:event, facilitator_training: true)
        other_training = create(:event, facilitator_training: true)
        color = create(:form_field, form: survey, name: "Favorite color", answer_type: :single_select_radio)
        create(:form_answer, form_submission: create(:form_submission, form: survey, event: training, role: "public"),
                             form_field: color, submitted_answer: "Blue")
        create(:form_answer, form_submission: create(:form_submission, form: survey, event: other_training, role: "public"),
                             form_field: color, submitted_answer: "Red")

        get results_form_path(survey, event_id: training.id)

        expect(response.body).to include("Blue")
        expect(response.body).not_to include("Red")
      end

      it "offers every event the form has submissions for in the event picker" do
        survey = create(:form, :standalone, role: "day_1_survey", slug: "eval-day-1", published: true)
        training = create(:event, facilitator_training: true)
        other_training = create(:event, facilitator_training: true)
        create(:form_field, form: survey, name: "Favorite color", answer_type: :single_select_radio)
        create(:form_submission, form: survey, event: training, role: "public")
        create(:form_submission, form: survey, event: other_training, role: "public")

        get results_form_path(survey)

        expect(response.body).to include("All events")
        expect(response.body).to include(%(value="#{training.id}"))
        expect(response.body).to include(%(value="#{other_training.id}"))
      end

      it "offers no event picker when every submission is event-less" do
        form = create(:form, :standalone)
        create(:form_field, form: form, name: "Favorite color", answer_type: :single_select_radio)
        create(:form_submission, form: form)

        get results_form_path(form)

        expect(response.body).not_to include("All events")
      end

      it "ignores an event_id the form has no submissions for" do
        form = create(:form, :standalone)
        event = create(:event)
        color = create(:form_field, form: form, name: "Favorite color", answer_type: :single_select_radio)
        create(:form_answer, form_submission: create(:form_submission, form: form), form_field: color,
                             submitted_answer: "Blue")

        get results_form_path(form, event_id: event.id)

        expect(response.body).to include("Blue")
      end

      it "keeps the event on the subnav's editor tabs" do
        survey = create(:form, :standalone, role: "day_1_survey", slug: "eval-day-1", published: true)
        training = create(:event, facilitator_training: true)
        create(:form_submission, form: survey, event: training, role: "public")

        get results_form_path(survey, event_id: training.id)

        expect(response.body).to include(edit_form_path(survey, event_id: training.id))
      end

      it "narrows the visible question cards to those matching the question filter" do
        form = create(:form, :standalone)
        create(:form_field, form: form, name: "Favorite color", answer_type: :single_select_radio)
        create(:form_field, form: form, name: "Favorite food", answer_type: :single_select_radio)
        create(:form_submission, form: form)

        get results_form_path(form, question: "color")

        expect(response.body).to include("Favorite color")
        expect(response.body).not_to include("Favorite food")
      end

      it "says nothing about a question search on a form that asks no questions" do
        form = create(:form, :standalone)
        create(:form_field, form: form, answer_type: :group_header)
        create(:form_submission, form: form)

        get results_form_path(form)

        expect(response.body).not_to include("No questions match")
      end

      it "links a text question's responses to the form answers index filtered to that question" do
        form = create(:form, :standalone, name: "Survey")
        thoughts = create(:form_field, form: form, name: "Any thoughts", answer_type: :free_form_input_paragraph)
        create(:form_answer, form_submission: create(:form_submission, form: form),
                             form_field: thoughts, submitted_answer: "Loved it")

        get results_form_path(form)

        doc = Nokogiri::HTML(response.body)
        hrefs = doc.css("a").map { |a| a["href"] }.compact
        expect(hrefs).to include(form_answers_path(form_id: form.id, question: "Any thoughts",
                                                   form_field_id: thoughts.id, return_to: "form_results"))
      end

      it "carries the selected event into the form answers links" do
        form = create(:form)
        event = create(:event)
        create(:event_form, form: form, event: event, role: "registration")
        thoughts = create(:form_field, form: form, name: "Any thoughts", answer_type: :free_form_input_paragraph)
        create(:form_answer, form_submission: create(:form_submission, form: form, event: event),
                             form_field: thoughts, submitted_answer: "Loved it")

        get results_form_path(form, event_id: event.id)

        doc = Nokogiri::HTML(response.body)
        hrefs = doc.css("a").map { |a| a["href"] }.compact
        expect(hrefs).to include(form_answers_path(form_id: form.id, question: "Any thoughts", form_field_id: thoughts.id,
                                                   event_id: event.id, return_to: "form_results"))
      end

      it "carries the submitted date range into the form answers links" do
        form = create(:form, :standalone)
        thoughts = create(:form_field, form: form, name: "Any thoughts", answer_type: :free_form_input_paragraph)
        create(:form_answer, form_submission: create(:form_submission, form: form, created_at: Date.new(2026, 6, 5)),
                             form_field: thoughts, submitted_answer: "Loved it")

        get results_form_path(form, start_date: "2026-05-01", end_date: "2026-07-01")

        doc = Nokogiri::HTML(response.body)
        hrefs = doc.css("a").map { |a| a["href"] }.compact
        expect(hrefs).to include(form_answers_path(form_id: form.id, question: "Any thoughts",
                                                   form_field_id: thoughts.id,
                                                   start_date: "2026-05-01", end_date: "2026-07-01",
                                                   return_to: "form_results"))
      end

      it "carries the selected organization into the form answers links" do
        form = create(:form)
        org = create(:organization)
        create(:event_form, form: form, event: create(:event), role: "registration")
        thoughts = create(:form_field, form: form, name: "Any thoughts", answer_type: :free_form_input_paragraph)
        linked = create(:form_submission, form: form)
        linked.link_organization!(org.id)
        create(:form_answer, form_submission: linked, form_field: thoughts, submitted_answer: "Loved it")

        get results_form_path(form, organization_id: org.id)

        doc = Nokogiri::HTML(response.body)
        hrefs = doc.css("a").map { |a| a["href"] }.compact
        expect(hrefs).to include(form_answers_path(form_id: form.id, question: "Any thoughts", form_field_id: thoughts.id,
                                                   organization_id: org.id, return_to: "form_results"))
      end

      it "carries the results filters and the card into a response's View submission link" do
        form = create(:form, :standalone)
        org = create(:organization)
        thoughts = create(:form_field, form: form, name: "Any thoughts", answer_type: :free_form_input_paragraph)
        submission = create(:form_submission, form: form)
        submission.link_organization!(org.id)
        create(:form_answer, form_submission: submission, form_field: thoughts, submitted_answer: "Loved it")

        get results_form_path(form, organization_id: org.id)

        hrefs = Nokogiri::HTML(response.body).css("a").map { |a| a["href"] }.compact
        expect(hrefs).to include(form_submission_path(submission, return_to: "form_results", form_id: form.id,
                                                      form_field_id: thoughts.id, question: "Any thoughts", organization_id: org.id))
      end

      # The footer counts who answered this question, not who submitted the form.
      it "footers each card with the submissions that answered that question" do
        form = create(:form, :standalone, name: "Survey")
        thoughts = create(:form_field, form: form, name: "Any thoughts", answer_type: :free_form_input_paragraph)
        create(:form_answer, form_submission: create(:form_submission, form: form),
                             form_field: thoughts, submitted_answer: "Loved it")
        create(:form_submission, form: form)

        get results_form_path(form)

        expect(response.body).to include("View 1 submission")
        hrefs = Nokogiri::HTML(response.body).css("a").map { |a| a["href"] }.compact
        expect(hrefs).to include(form_submissions_path(form_id: form.id, form_field_id: thoughts.id,
                                                       question: "Any thoughts", return_to: "form_results"))
      end

      # No list can be narrowed to "only the write-ins", so the sub-card borrows its
      # question's counts and destinations rather than showing a number it can't open.
      it "gives the written-in sub-card its question's answer and submission links" do
        form = create(:form, :standalone)
        heard = create(:form_field, form: form, name: "How did you hear about us?",
                       answer_type: :single_select_radio)
        # The write-in card only appears for an option the field marks as "specify".
        heard.answer_options << AnswerOption.create!(name: "Other", position: 1)
        create(:form_answer, form_submission: create(:form_submission, form: form),
                             form_field: heard, submitted_answer: "Other: Facebook group")

        get results_form_path(form)

        expect(response.body).to include("How did you hear about us?: written-in answers")
        hrefs = Nokogiri::HTML(response.body).css("a").map { |a| a["href"] }.compact
        expect(hrefs).to include(form_answers_path(form_id: form.id, question: heard.name,
                                                   form_field_id: heard.id, return_to: "form_results"))
        expect(hrefs).to include(form_submissions_path(form_id: form.id, form_field_id: heard.id,
                                                       question: heard.name, return_to: "form_results"))
      end

      it "links a file question's upload count to those answers" do
        form = create(:form, :standalone)
        upload = create(:form_field, form: form, name: "Sample of your work", answer_type: :file_upload)
        create(:form_answer, form_submission: create(:form_submission, form: form),
                             form_field: upload, submitted_answer: "sample.jpg")

        get results_form_path(form)

        count = Nokogiri::HTML(response.body).css("a").find { |a| a.text.include?("file uploaded") }
        expect(count).to be_present
        expect(count["href"]).to eq(form_answers_path(form_id: form.id, question: "Sample of your work",
                                                      form_field_id: upload.id, return_to: "form_results"))
      end

      # answered_count on a number question counts only the answers that parse as
      # numbers, so a link would undercount the list it opened.
      it "leaves a number question's card unlinked" do
        form = create(:form, :standalone)
        served = create(:form_field, form: form, name: "People served",
                        answer_type: :free_form_input_one_line, input_type: :number_integer)
        create(:form_answer, form_submission: create(:form_submission, form: form),
                             form_field: served, submitted_answer: "12")
        create(:form_answer, form_submission: create(:form_submission, form: form),
                             form_field: served, submitted_answer: "varies")

        get results_form_path(form)

        expect(response.body).to include("People served")
        hrefs = Nokogiri::HTML(response.body).css("a").map { |a| a["href"] }.compact
        expect(hrefs).not_to include(form_answers_path(form_id: form.id, question: "People served",
                                                       form_field_id: served.id, return_to: "form_results"))
      end

      it "counts a charted question's answers in its header too, linking to them" do
        form = create(:form, :standalone)
        color = create(:form_field, form: form, name: "Favorite color", answer_type: :single_select_radio)
        create(:form_answer, form_submission: create(:form_submission, form: form),
                             form_field: color, submitted_answer: "Blue")
        create(:form_answer, form_submission: create(:form_submission, form: form),
                             form_field: color, submitted_answer: "Red")

        get results_form_path(form)

        count = Nokogiri::HTML(response.body).css("a").find { |a| a.text.strip == "2 answers" }
        expect(count).to be_present
        expect(count["href"]).to eq(form_answers_path(form_id: form.id, question: "Favorite color",
                                                      form_field_id: color.id, return_to: "form_results"))
      end

      it "counts a text question's own answers in its header, linking to them" do
        form = create(:form, :standalone)
        thoughts = create(:form_field, form: form, name: "Any thoughts", answer_type: :free_form_input_paragraph)
        create(:form_answer, form_submission: create(:form_submission, form: form),
                             form_field: thoughts, submitted_answer: "Loved it")
        create(:form_submission, form: form)

        get results_form_path(form)

        expect(response.body).to include("1 answer")
        expect(response.body).not_to include("View all 1 response")
      end

      it "hangs a response's submission link on its byline rather than a View label" do
        form = create(:form, :standalone)
        person = create(:person, first_name: "Priya", last_name: "Patel")
        thoughts = create(:form_field, form: form, name: "Any thoughts", answer_type: :free_form_input_paragraph)
        submission = create(:form_submission, form: form, person: person)
        create(:form_answer, form_submission: submission, form_field: thoughts, submitted_answer: "Loved it")

        get results_form_path(form)

        byline = Nokogiri::HTML(response.body).css("a").find do |a|
          a["href"] == form_submission_path(submission, return_to: "form_results",
                                            form_id: form.id, form_field_id: thoughts.id, question: "Any thoughts")
        end
        expect(byline).to be_present
        expect(byline.text).to include("Priya Patel")
        expect(byline.text.strip).not_to eq("View")
      end

      it "anchors each question card so a return link can scroll back to it" do
        form = create(:form, :standalone)
        color = create(:form_field, form: form, name: "Favorite color", answer_type: :single_select_radio)
        create(:form_answer, form_submission: create(:form_submission, form: form),
                             form_field: color, submitted_answer: "Blue")

        get results_form_path(form)

        expect(Nokogiri::HTML(response.body).at_css("#form-question-#{color.id}")).to be_present
      end

      it "carries the question search out as results_question, so `question` stays the drilled-into card" do
        form = create(:form, :standalone)
        thoughts = create(:form_field, form: form, name: "Any thoughts", answer_type: :free_form_input_paragraph)
        create(:form_answer, form_submission: create(:form_submission, form: form),
                             form_field: thoughts, submitted_answer: "Loved it")

        get results_form_path(form, question: "thoughts")

        hrefs = Nokogiri::HTML(response.body).css("a").map { |a| a["href"] }.compact
        expect(hrefs).to include(form_answers_path(form_id: form.id, question: "Any thoughts",
                                                   form_field_id: thoughts.id, results_question: "thoughts",
                                                   return_to: "form_results"))
      end

      it "says a filter emptied the rollup rather than that the form has no submissions" do
        form = create(:form, :standalone)
        create(:form_submission, form: form)

        get results_form_path(form, organization_id: create(:organization).id)

        expect(response.body).to include("No submissions match the selected filters yet.")
        expect(response.body).not_to include("No submissions to this form yet.")
      end
    end

    context "as a regular user" do
      before { sign_in user }

      it "denies access" do
        form = create(:form, :standalone)
        get results_form_path(form)
        expect(response).to redirect_to(root_path)
      end
    end
  end

  describe "GET /forms/:id/edit_sections" do
    before { sign_in admin }

    it "shows section checkboxes for existing form" do
      form = FormBuilderService.new(name: "Editable", sections: %i[person_identifier]).call
      get edit_sections_form_path(form)
      expect(response).to have_http_status(:success)
      expect(response.body).to include("Person identifier")
    end

    it "lists an included section's actual fields behind an expandable toggle" do
      form = FormBuilderService.new(name: "Editable", sections: %i[person_identifier]).call
      get edit_sections_form_path(form)
      expect(response.body).to include("Preferred first name")
      expect(response.body).to include('data-controller="form-section-toggle expandable-card"')
    end

    it "shows custom sections with a custom indicator" do
      form = FormBuilderService.new(name: "Editable", sections: %i[person_identifier]).call
      form.form_fields.create!(name: "My Special Section", answer_type: :group_header,
                               status: :active, position: 100, required: false)

      get edit_sections_form_path(form)

      expect(response.body).to include("My Special Section")
      expect(response.body).to include("Custom sections")
    end
  end

  describe "PATCH /forms/:id/update_sections" do
    before { sign_in admin }

    it "adds new sections to existing form" do
      form = FormBuilderService.new(name: "Growing", sections: %i[person_identifier]).call
      initial_count = form.form_fields.count

      patch update_sections_form_path(form), params: {
        sections: %w[person_identifier consent]
      }

      form.reload
      expect(form.sections).to include("consent")
      expect(form.form_fields.count).to be > initial_count
      expect(response).to redirect_to(edit_form_path(form))
    end

    it "removes sections from existing form" do
      form = FormBuilderService.new(name: "Shrinking", sections: %i[person_identifier consent]).call
      patch update_sections_form_path(form), params: {
        sections: %w[person_identifier]
      }

      form.reload
      expect(form.sections).not_to include("consent")
      expect(form.form_fields.where(section: "consent")).to be_empty
    end

    it "rejects empty sections" do
      form = FormBuilderService.new(name: "Protected", sections: %i[person_identifier]).call
      patch update_sections_form_path(form), params: { sections: [] }
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "leaves the form untouched when the section set is unchanged" do
      form = FormBuilderService.new(name: "Unchanged", sections: %i[person_identifier consent]).call
      original_ids = form.form_fields.pluck(:id).sort
      expect(FormBuilderService).not_to receive(:update_sections!)

      patch update_sections_form_path(form), params: {
        sections: %w[consent person_identifier]
      }

      form.reload
      expect(form.form_fields.pluck(:id).sort).to eq(original_ids)
      expect(response).to redirect_to(edit_form_path(form))
    end

    it "removes a custom section the user unchecked" do
      form = FormBuilderService.new(name: "Custom", sections: %i[person_identifier]).call
      header = form.form_fields.create!(name: "My Special Section", answer_type: :group_header,
                                        status: :active, position: 100, required: false)

      patch update_sections_form_path(form), params: {
        sections: %w[person_identifier],
        custom_sections: [ header.id ],
        kept_custom_sections: []
      }

      expect(FormField.where(id: header.id)).to be_empty
      expect(response).to redirect_to(edit_form_path(form))
    end

    it "keeps a custom section that stays checked" do
      form = FormBuilderService.new(name: "Custom", sections: %i[person_identifier]).call
      header = form.form_fields.create!(name: "My Special Section", answer_type: :group_header,
                                        status: :active, position: 100, required: false)

      patch update_sections_form_path(form), params: {
        sections: %w[person_identifier],
        custom_sections: [ header.id ],
        kept_custom_sections: [ header.id ]
      }

      expect(FormField.where(id: header.id)).to exist
    end
  end

  describe "PUT /forms/:id/reorder_fields" do
    before { sign_in admin }

    it "reorders fields" do
      form = FormBuilderService.new(name: "Reorder", sections: %i[person_identifier]).call
      fields = form.form_fields.reorder(position: :asc)
      new_positions = fields.map.with_index { |f, i| { id: f.id, position: fields.size - i } }

      put reorder_fields_form_path(form),
        params: { positions: new_positions }.to_json,
        headers: { "Content-Type" => "application/json" }

      expect(response).to have_http_status(:ok)
    end
  end
end
