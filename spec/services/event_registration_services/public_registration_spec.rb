require "rails_helper"

RSpec.describe EventRegistrationServices::PublicRegistration do
  let(:event) { create(:event, :published, :publicly_visible) }
  let(:form) do
    f = FormBuilderService.new(
      name: "Extended Event Registration",
      sections: %i[person_identifier person_contact_info person_background professional_info marketing scholarship payment consent]
    ).call
    event.event_forms.create!(form: f, role: "registration")
    f
  end

  def field_id(key)
    form.form_fields.find_by!(field_identifier: key).id.to_s
  end

  def base_form_params(first_name:, last_name:, email:)
    {
      field_id("first_name") => first_name,
      field_id("last_name") => last_name,
      field_id("primary_email") => email,
      field_id("primary_email_type") => "personal"
    }
  end

  describe "portal access" do
    let(:params) { base_form_params(first_name: "Sam", last_name: "Rowe", email: "sam-portal@example.com") }

    it "creates the registrant's user account with basic access" do
      result = described_class.call(event: event, registration_form: form, form_params: params)
      user = result.event_registration.registrant.reload.user

      expect(user).to be_present
      expect(user.basic_access?).to be(true)
    end
  end

  describe "change attribution" do
    let(:params) { base_form_params(first_name: "Sam", last_name: "Rowe", email: "sam@example.com") }

    it "attributes the request's changes to the registration submission" do
      result = described_class.call(event: event, registration_form: form, form_params: params)

      expect(Current.form_submission_id).to eq(result.form_submission.id)
    end

    it "attributes nothing when the registration fails and rolls back" do
      allow(Quotes::CaptureFromSubmission).to receive(:call).and_raise(ActiveRecord::RecordInvalid.new(Person.new))

      result = described_class.call(event: event, registration_form: form, form_params: params)

      expect([ result.success?, Current.form_submission_id ]).to eq([ false, nil ])
    end
  end

  describe "concurrent submissions for one person" do
    # Two submissions at once each took a shared lock on the person (inserting rows
    # that reference them) and then waited on the other's to update them: a deadlock.
    it "row-locks a matched person before inserting anything that references them" do
      person = create(:person, first_name: "Sam", last_name: "Rowe", email: "sam@example.com")
      params = base_form_params(first_name: "Sam", last_name: "Rowe", email: "sam@example.com")
      statements = []
      callback = ->(*, payload) { statements << payload[:sql] }

      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
        described_class.call(event: event, registration_form: form, form_params: params)
      end

      lock = statements.index { |sql| sql.match?(/FROM `people`.*`people`.`id` = #{person.id}.*FOR UPDATE/m) }
      first_insert = statements.index { |sql| sql.start_with?("INSERT") }
      expect(lock).to be < first_insert
    end
  end

  describe "registration status" do
    it "leaves an on-demand facilitator-training registration as registered" do
      on_demand = create(:event, :published, :publicly_visible, facilitator_training: true, on_demand: true)
      on_demand.event_forms.create!(form: form, role: "registration")

      result = described_class.call(event: on_demand, registration_form: form,
                                    form_params: base_form_params(first_name: "Sam", last_name: "Rowe", email: "sam@example.com"))

      expect(result.event_registration.status).to eq("registered")
    end

    it "leaves a scheduled event's registration as registered" do
      result = described_class.call(event: event, registration_form: form,
                                    form_params: base_form_params(first_name: "Sam", last_name: "Rowe", email: "sam@example.com"))

      expect(result.event_registration.status).to eq("registered")
    end
  end

  describe "affiliation creation" do
    # A facilitator affiliation is only minted off a facilitator-training event.
    let(:event) { create(:event, :published, :publicly_visible, facilitator_training: true) }
    let!(:organization) { create(:organization, name: "Helping Hands") }

    def register_with(position:)
      params = base_form_params(first_name: "Sam", last_name: "Rowe", email: "sam@example.com").merge(
        field_id(FormField::ORGANIZATION_NAME_FIELD_IDENTIFIER) => "Helping Hands"
      )
      params[field_id(FormField::ORGANIZATION_POSITION_FIELD_IDENTIFIER)] = position if position
      described_class.call(event: event, registration_form: form, form_params: params)
      Person.find_by(email: "sam@example.com")
    end

    def mark_attended(person)
      event.event_registrations.find_by!(registrant: person).update!(status: "attended")
      person
    end

    # Registering confers nothing yet: the facilitator affiliation waits for the
    # registration to be marked attended (ADR-0003 D6e).
    it "creates only the job affiliation from the typed position until they're marked attended" do
      person = register_with(position: "Counselor")
      expect(person.affiliations.where(organization: organization).pluck(:title)).to contain_exactly("Counselor")

      mark_attended(person)
      expect(person.affiliations.where(organization: organization).map(&:display_title))
        .to contain_exactly("Counselor", "Facilitator")
    end

    it "records an untitled job at registration when no position was typed" do
      person = register_with(position: nil)

      expect(person.affiliations.map { |a| [ a.type, a.title ] }).to contain_exactly([ "job", nil ])
    end

    # The facilitator affiliation is dated to the training, not to the day they were
    # marked attended — the whole New/Ongoing/Reinstate rule leans on that, since an
    # affiliation starting ON the training isn't prior history (ADR-0001 D8).
    it "dates the facilitator affiliation to the event's start date once marked attended" do
      person = mark_attended(register_with(position: nil))

      facilitator = person.affiliations.find_by(organization: organization, type: "facilitator")
      expect(facilitator.start_date).to eq(event.starts_on)
      expect(organization.reload.facilitator_status_on(event.starts_on)).to eq(:new)
    end

    # A Pacific-evening start is already the next day in UTC. The minted row must take
    # the event's Pacific day — the one the dashboard anchors on — or it lands a day
    # off from its own training's anchor.
    it "dates the facilitator affiliation to the event's Pacific day, the dashboard's anchor" do
      event.update!(start_date: Time.utc(2026, 11, 14, 3, 0), end_date: Time.utc(2026, 11, 14, 6, 0))
      person = mark_attended(register_with(position: nil))

      facilitator = person.affiliations.find_by(organization: organization, type: "facilitator")
      expect(facilitator.start_date).to eq(Date.new(2026, 11, 13))
      expect(organization.reload.facilitator_program_status(as_of: event.starts_on).status).to eq(:new)
    end

    it "links the created affiliations to the organization address built from the form" do
      params = base_form_params(first_name: "Sam", last_name: "Rowe", email: "sam@example.com").merge(
        field_id(FormField::ORGANIZATION_NAME_FIELD_IDENTIFIER) => "Helping Hands",
        field_id(FormField::ORGANIZATION_POSITION_FIELD_IDENTIFIER) => "Counselor",
        field_id("organization_street") => "1 Main St",
        field_id("organization_city") => "Austin",
        field_id("organization_state") => "TX",
        field_id("organization_zip") => "78701",
        field_id("organization_country") => "USA"
      )
      described_class.call(event: event, registration_form: form, form_params: params)
      person = mark_attended(Person.find_by(email: "sam@example.com"))

      address = organization.addresses.find_by(city: "Austin")
      expect(address).to be_present
      expect(address.country).to eq("USA")
      linked = person.affiliations.where(organization: organization)
      expect(linked.map(&:display_title)).to contain_exactly("Counselor", "Facilitator")
      expect(linked.map(&:organization_address)).to all(eq(address))
    end

    it "leaves the affiliations' organization address nil when no organization city was typed" do
      person = register_with(position: "Counselor")

      expect(person.affiliations.where(organization: organization).map(&:organization_address)).to all(be_nil)
    end

    it "creates only the job affiliation for a non-facilitator-training event" do
      event.update!(facilitator_training: false)

      person = mark_attended(register_with(position: "Counselor"))

      expect(person.affiliations.where(organization: organization).map(&:display_title))
        .to contain_exactly("Counselor")
    end

    it "links the created affiliations to the resulting registration" do
      person = mark_attended(register_with(position: "Counselor"))

      registration = event.event_registrations.find_by(registrant: person)
      expect(person.affiliations.where(organization: organization).map(&:event_registration))
        .to all(eq(registration))
    end
  end

  describe "registration organizations" do
    let!(:organization) { create(:organization, name: "Helping Hands") }

    def register_with_org(org_name)
      params = base_form_params(first_name: "Sam", last_name: "Rowe", email: "sam@example.com").merge(
        field_id(FormField::ORGANIZATION_NAME_FIELD_IDENTIFIER) => org_name
      )
      described_class.call(event: event, registration_form: form, form_params: params)
      event.event_registrations.find_by!(registrant: Person.find_by(email: "sam@example.com"))
    end

    it "connects only the organization submitted through the form" do
      registration = register_with_org("Helping Hands")

      expect(registration.organizations).to contain_exactly(organization)
    end

    it "does not connect the registrant's other active affiliations" do
      person = create(:person, email: "sam@example.com", last_name: "Rowe", first_name: "Sam")
      other_org = create(:organization, name: "Unrelated Org")
      create(:affiliation, person: person, organization: other_org)

      registration = register_with_org("Helping Hands")

      expect(registration.organizations).to contain_exactly(organization)
    end

    it "connects no organizations when none is submitted" do
      params = base_form_params(first_name: "Sam", last_name: "Rowe", email: "sam@example.com")
      described_class.call(event: event, registration_form: form, form_params: params)
      registration = event.event_registrations.find_by!(registrant: Person.find_by(email: "sam@example.com"))

      expect(registration.organizations).to be_empty
    end

    it "adds the new org to the same registration when the registrant applies again" do
      second_org = create(:organization, name: "Second Org")
      first = register_with_org("Helping Hands")
      second = register_with_org("Second Org")

      expect(second).to eq(first)
      expect(first.organizations).to contain_exactly(organization, second_org)
    end
  end

  describe "racial/ethnic identity" do
    it "stores the racial/ethnic identity on a new registrant" do
      params = base_form_params(first_name: "Ada", last_name: "Lin", email: "ada@example.com").merge(
        field_id("racial_ethnic_identity") => "Asian"
      )

      described_class.call(event: event, registration_form: form, form_params: params)

      expect(Person.find_by!(email: "ada@example.com").racial_ethnic_identity).to eq("Asian")
    end

    it "overwrites a racial/ethnic identity already on file with the latest answer" do
      existing = create(:person, first_name: "Ada", last_name: "Lin",
                                 email: "ada@example.com", racial_ethnic_identity: "Multi-racial")
      params = base_form_params(first_name: "Ada", last_name: "Lin", email: "ada@example.com").merge(
        field_id("racial_ethnic_identity") => "Asian"
      )

      described_class.call(event: event, registration_form: form, form_params: params)

      expect(existing.reload.racial_ethnic_identity).to eq("Asian")
    end

    it "leaves a racial/ethnic identity on file untouched when the answer is blank" do
      existing = create(:person, first_name: "Ada", last_name: "Lin",
                                 email: "ada@example.com", racial_ethnic_identity: "Multi-racial")
      params = base_form_params(first_name: "Ada", last_name: "Lin", email: "ada@example.com").merge(
        field_id("racial_ethnic_identity") => ""
      )

      described_class.call(event: event, registration_form: form, form_params: params)

      expect(existing.reload.racial_ethnic_identity).to eq("Multi-racial")
    end
  end

  describe "content sharing preferences" do
    let(:form) do
      f = FormBuilderService.new(
        name: "Registration with sharing preferences",
        sections: %i[person_identifier person_contact_info content_sharing_preferences]
      ).call
      event.event_forms.create!(form: f, role: "registration")
      f
    end

    def register(answers)
      params = base_form_params(first_name: "Ada", last_name: "Lin", email: "ada@example.com").merge(answers)
      described_class.call(event: event, registration_form: form, form_params: params)
      Person.find_by!(email: "ada@example.com")
    end

    it "writes both answers through to the registrant's profile" do
      person = register(
        field_id("anonymous_contributions") => Person::ANONYMOUS_CONTRIBUTIONS_OPTIONS[true],
        field_id("display_name_preference") => Person::DISPLAY_NAME_PREFERENCE_LABELS["first_name_only"]
      )

      expect(person.anonymous_contributions).to be(true)
      expect(person.display_name_preference).to eq("first_name_only")
    end

    it "leaves preferences on file untouched when the questions go unanswered" do
      existing = create(:person, first_name: "Ada", last_name: "Lin", email: "ada@example.com",
                                 anonymous_contributions: true, display_name_preference: "first_name_only")

      register(field_id("anonymous_contributions") => "")

      expect(existing.reload.anonymous_contributions).to be(true)
      expect(existing.display_name_preference).to eq("first_name_only")
    end

    # A plain Person update, so the Ahoy trail behind the "what this submission
    # changed" page picks it up like any other profile edit (see
    # FormSubmissionChanges for how the coded value is labelled).
    it "records the edit on the Person so the audit trail carries it" do
      existing = create(:person, first_name: "Ada", last_name: "Lin", email: "ada@example.com",
                                 anonymous_contributions: false)

      expect {
        register(field_id("anonymous_contributions") => Person::ANONYMOUS_CONTRIBUTIONS_OPTIONS[true])
      }.to change { existing.reload.anonymous_contributions }.from(false).to(true)
    end
  end

  describe "expected payment method" do
    it "records the chosen payment method on a new registration" do
      params = base_form_params(first_name: "Pat", last_name: "Doe", email: "pat@example.com").merge(
        field_id("payment_method") => "Check"
      )

      described_class.call(event: event, registration_form: form, form_params: params)

      expect(EventRegistration.last.expected_payment_method).to eq("Check")
    end

    it "updates the expected payment method when an existing registrant re-registers" do
      person = create(:person, first_name: "Pat", last_name: "Doe", email: "pat@example.com")
      create(:event_registration, event: event, registrant: person, expected_payment_method: "Check")
      params = base_form_params(first_name: "Pat", last_name: "Doe", email: "pat@example.com").merge(
        field_id("payment_method") => "Credit card (now)"
      )

      described_class.call(event: event, registration_form: form, form_params: params)

      expect(event.event_registrations.find_by(registrant: person).expected_payment_method).to eq("Credit card (now)")
    end
  end

  describe "someone else will pay" do
    it "flags the registration when the registrant answers someone else will pay" do
      params = base_form_params(first_name: "Pat", last_name: "Doe", email: "pat@example.com").merge(
        field_id("someone_else_will_pay") => "Yes"
      )

      described_class.call(event: event, registration_form: form, form_params: params)

      expect(EventRegistration.last.someone_else_will_pay).to be(true)
    end

    it "leaves the flag off when the registrant answers they will pay themselves" do
      params = base_form_params(first_name: "Pat", last_name: "Doe", email: "pat@example.com").merge(
        field_id("someone_else_will_pay") => "No"
      )

      described_class.call(event: event, registration_form: form, form_params: params)

      expect(EventRegistration.last.someone_else_will_pay).to be(false)
    end

    it "updates the flag when an existing registrant re-registers" do
      person = create(:person, first_name: "Pat", last_name: "Doe", email: "pat@example.com")
      create(:event_registration, event: event, registrant: person, someone_else_will_pay: false)
      params = base_form_params(first_name: "Pat", last_name: "Doe", email: "pat@example.com").merge(
        field_id("someone_else_will_pay") => "Yes"
      )

      described_class.call(event: event, registration_form: form, form_params: params)

      expect(event.event_registrations.find_by(registrant: person).someone_else_will_pay).to be(true)
    end

    it "does not clobber an existing flag when the answer is blank" do
      person = create(:person, first_name: "Pat", last_name: "Doe", email: "pat@example.com")
      create(:event_registration, event: event, registrant: person, someone_else_will_pay: true)
      params = base_form_params(first_name: "Pat", last_name: "Doe", email: "pat@example.com").merge(
        field_id("someone_else_will_pay") => ""
      )

      described_class.call(event: event, registration_form: form, form_params: params)

      expect(event.event_registrations.find_by(registrant: person).someone_else_will_pay).to be(true)
    end
  end

  describe "News subscription capture" do
    let!(:news) { create(:topic_subscription_type, name: "News") }

    it "subscribes the registrant to News with the event as the source when they opt in" do
      params = base_form_params(first_name: "Coco", last_name: "Lee", email: "coco@example.com").merge(
        field_id("communication_consent") => [ "Yes" ]
      )

      described_class.call(event: event, registration_form: form, form_params: params)
      person = Person.find_by!(email: "coco@example.com")

      subscription = person.topic_subscriptions.active.for_topic_type(news).sole
      expect(subscription.source).to eq("#{event.start_date.to_date.iso8601} #{event.title} registration")
    end

    it "does not subscribe when the consent box is left unchecked" do
      params = base_form_params(first_name: "Coco", last_name: "Lee", email: "coco@example.com").merge(
        field_id("communication_consent") => [ "" ]
      )

      described_class.call(event: event, registration_form: form, form_params: params)

      expect(Person.find_by!(email: "coco@example.com").topic_subscriptions).to be_empty
    end

    it "does not add a second active subscription when one already exists" do
      person = create(:person, first_name: "Coco", last_name: "Lee", email: "coco@example.com")
      create(:topic_subscription, person: person, topic_subscription_type: news, source: "Earlier")
      params = base_form_params(first_name: "Coco", last_name: "Lee", email: "coco@example.com").merge(
        field_id("communication_consent") => [ "Yes" ]
      )

      described_class.call(event: event, registration_form: form, form_params: params)

      expect(person.topic_subscriptions.active.for_topic_type(news).sole.source).to eq("Earlier")
    end
  end

  describe "structured contact and organization data" do
    it "stores the mailing country on a new registrant's address" do
      params = base_form_params(first_name: "Ada", last_name: "Lin", email: "ada@example.com").merge(
        field_id("mailing_street") => "1 Main St",
        field_id("mailing_city") => "Oakland",
        field_id("mailing_state") => "CA",
        field_id("mailing_zip") => "94601",
        field_id("mailing_country") => "USA"
      )

      described_class.call(event: event, registration_form: form, form_params: params)
      person = Person.find_by!(email: "ada@example.com")

      expect(person.addresses.find_by(primary: true).country).to eq("USA")
    end

    it "updates a returning registrant's address when the city, state, and street are spelled differently" do
      person = create(:person, email: "ada@example.com", first_name: "Ada", last_name: "Lin")
      existing = create(:address, addressable: person, street_address: "9 Elm Road", city: "Saint Louis", state: "Missouri",
                                  zip_code: "", primary: true)
      params = base_form_params(first_name: "Ada", last_name: "Lin", email: "ada@example.com").merge(
        field_id("mailing_street") => "9 Elm Rd",
        field_id("mailing_city") => "St. Louis",
        field_id("mailing_state") => "MO",
        field_id("mailing_zip") => "63101"
      )

      described_class.call(event: event, registration_form: form, form_params: params)

      expect(person.addresses.reload).to eq([ existing ])
      expect(existing.reload).to have_attributes(street_address: "9 Elm Road", zip_code: "63101")
    end

    context "with a matched organization" do
      let!(:organization) { create(:organization, name: "Helping Hands") }

      def register_with_org(extra)
        params = base_form_params(first_name: "Sam", last_name: "Rowe", email: "sam@example.com").merge(
          field_id(FormField::ORGANIZATION_NAME_FIELD_IDENTIFIER) => "Helping Hands"
        ).merge(extra)
        described_class.call(event: event, registration_form: form, form_params: params)
      end

      it "fills website, organization type, and address country" do
        register_with_org(
          field_id("organization_website") => "helpinghands.org",
          field_id("organization_type") => "501c3/nonprofit",
          field_id("organization_street") => "5 Oak Ave",
          field_id("organization_city") => "Reno",
          field_id("organization_state") => "NV",
          field_id("organization_zip") => "89501",
          field_id("organization_country") => "USA"
        )
        organization.reload

        expect(organization.organization_type).to eq("501c3/nonprofit")
        expect(organization.website_url).to include("helpinghands.org")
        expect(organization.addresses.find_by(primary: true).country).to eq("USA")
      end

      # find_organization only ever finds, so a registrant always changes an org
      # that already existed — the admin linking page shows what they changed.
      it "records what the registrant's answers filled on the registration's org link" do
        result = register_with_org(
          field_id("organization_website") => "helpinghands.org",
          field_id("organization_city") => "Reno",
          field_id("organization_state") => "NV"
        )

        link = result.event_registration.event_registration_organizations.find_by!(organization: organization)
        expect(link.form_autofill_changes.map(&:description)).to contain_exactly("Website", "Work address in Reno")
      end

      # The admin linking page pairs answers to orgs by this pin. Without it the
      # pairing falls back to matching the org's current name against what the
      # registrant typed, which an admin renaming the org would silently break.
      it "pins the submission the registrant's answers came from on the org link" do
        result = register_with_org(field_id("organization_website") => "helpinghands.org")

        link = result.event_registration.event_registration_organizations.find_by!(organization: organization)
        expect(link.form_submission).to eq(result.form_submission)
      end

      it "overwrites an existing website with the latest answer" do
        organization.update!(website_url: "https://existing.org")

        register_with_org(field_id("organization_website") => "helpinghands.org")

        expect(organization.reload.website_url).to include("helpinghands.org")
      end

      it "stores the org address as a work address" do
        register_with_org(
          field_id("organization_street") => "5 Oak Ave",
          field_id("organization_city") => "Reno",
          field_id("organization_state") => "NV",
          field_id("organization_zip") => "89501"
        )

        expect(organization.addresses.last.address_type).to eq("work")
      end

      # street/ZIP are NOT NULL columns, so passing a skipped answer straight
      # through used to blow up the whole registration.
      it "stores the org address when the registrant skipped the street and ZIP" do
        result = register_with_org(
          field_id("organization_city") => "Reno",
          field_id("organization_state") => "NV"
        )

        expect(result).to be_success
        expect(organization.addresses.find_by(city: "Reno")).to have_attributes(street_address: "", zip_code: "")
      end

      it "saves no org address when the registrant skipped the state, leaving the registration intact" do
        result = register_with_org(
          field_id("organization_street") => "5 Oak Ave",
          field_id("organization_city") => "Reno"
        )

        expect(result).to be_success
        expect(organization.addresses.find_by(city: "Reno")).to be_nil
      end

      it "makes the first org address primary" do
        register_with_org(
          field_id("organization_street") => "5 Oak Ave",
          field_id("organization_city") => "Reno",
          field_id("organization_state") => "NV",
          field_id("organization_zip") => "89501"
        )

        expect(organization.addresses.find_by(city: "Reno")).to be_primary
      end

      it "makes a newly added address the org's primary, keeping the old one as an active work address" do
        existing = organization.addresses.create!(
          street_address: "1 First St", city: "Tahoe", state: "CA", zip_code: "96150",
          locality: "Unknown", address_type: "work", primary: true
        )

        register_with_org(
          field_id("organization_street") => "5 Oak Ave",
          field_id("organization_city") => "Reno",
          field_id("organization_state") => "NV",
          field_id("organization_zip") => "89501"
        )

        expect(existing.reload).not_to be_primary
        expect(existing).not_to be_inactive
        expect(organization.addresses.find_by(city: "Reno")).to be_primary
      end
    end
  end

  describe "organization type sync" do
    let!(:organization) { create(:organization, name: "Helping Hands") }

    def register_with_organization_type(value)
      params = base_form_params(first_name: "Sam", last_name: "Rowe", email: "sam@example.com").merge(
        field_id(FormField::ORGANIZATION_NAME_FIELD_IDENTIFIER) => "Helping Hands",
        field_id("organization_type") => value
      )
      described_class.call(event: event, registration_form: form, form_params: params)
      organization.reload
    end

    it "folds an 'Other' answer into organization_type and the stripped free text into organization_type_other" do
      register_with_organization_type("Other: Equine therapy")

      expect(organization.organization_type).to eq("Other")
      expect(organization.organization_type_other).to eq("Equine therapy")
    end

    it "stores the answer as 'Other: <text>' on the form submission, like other specify options" do
      register_with_organization_type("Other: Equine therapy")

      answer = FormAnswer.joins(:form_field)
        .find_by(form_fields: { field_identifier: "organization_type" })
      expect(answer.submitted_answer).to eq("Other: Equine therapy")
    end

    it "captures the org-type 'Other' as an OtherResponse owned by the organization" do
      register_with_organization_type("Other: Equine therapy")

      response = organization.other_responses.sole
      expect([ response.text, response.kind, response.promotable? ])
        .to eq([ "Equine therapy", "organization_type", false ])
    end

    it "records the form answer the org-type 'Other' came from, so the review page can link its form" do
      register_with_organization_type("Other: Equine therapy")

      response = organization.other_responses.sole
      expect(response.source_form_answer.submitted_answer).to eq("Other: Equine therapy")
      expect(response.source_form_answer.form_field.field_identifier).to eq("organization_type")
    end

    it "does not capture an OtherResponse for a non-'Other' classification" do
      register_with_organization_type("501c3/nonprofit")

      expect(organization.other_responses).to be_empty
    end

    it "stores a non-'Other' classification with no organization_type_other" do
      register_with_organization_type("501c3/nonprofit")

      expect(organization.organization_type).to eq("501c3/nonprofit")
      expect(organization.organization_type_other).to be_nil
    end

    it "overwrites a previously stored type with the latest registrant's answer" do
      organization.update!(organization_type: "501c3/nonprofit", organization_type_other: nil)

      register_with_organization_type("Other: Equine therapy")

      expect(organization.organization_type).to eq("Other")
      expect(organization.organization_type_other).to eq("Equine therapy")
    end

    it "clears a stale organization_type_other when the latest answer is no longer 'Other'" do
      organization.update!(organization_type: "Other", organization_type_other: "Equine therapy")

      register_with_organization_type("Government agency")

      expect(organization.organization_type).to eq("Government agency")
      expect(organization.organization_type_other).to be_nil
    end
  end

  describe "legal first name" do
    let(:legal_field) { form.form_fields.find_by!(field_identifier: "legal_first_name") }

    it "saves the answer onto a new registrant" do
      params = base_form_params(first_name: "Bob", last_name: "Smith", email: "bob@example.com")
        .merge(legal_field.id.to_s => "Robert")

      described_class.call(event: event, registration_form: form, form_params: params)

      registrant = EventRegistration.last.registrant
      expect([ registrant.first_name, registrant.legal_first_name ]).to eq(%w[Bob Robert])
    end

    it "overwrites the legal first name of a returning registrant" do
      existing = create(:person, first_name: "Bob", legal_first_name: "Old",
                                 last_name: "Smith", email: "bob@example.com")
      params = base_form_params(first_name: "Bob", last_name: "Smith", email: "bob@example.com")
        .merge(legal_field.id.to_s => "Robert")

      described_class.call(event: event, registration_form: form, form_params: params)

      expect(existing.reload.legal_first_name).to eq("Robert")
    end

    it "uses the legal first name as the first name when no first name is answered, without repeating it" do
      params = base_form_params(first_name: "", last_name: "Smith", email: "bob@example.com")
        .merge(legal_field.id.to_s => "Robert")

      described_class.call(event: event, registration_form: form, form_params: params)

      registrant = EventRegistration.last.registrant
      expect([ registrant.first_name, registrant.legal_first_name ]).to eq([ "Robert", nil ])
    end

    it "matches a returning registrant by their legal first name" do
      existing = create(:person, first_name: "Robert", last_name: "Smith", email: "bob@example.com")
      params = base_form_params(first_name: "Bob", last_name: "Smith", email: "bob@example.com")
        .merge(legal_field.id.to_s => "Robert")

      expect {
        described_class.call(event: event, registration_form: form, form_params: params)
      }.not_to change(Person, :count)

      expect(EventRegistration.last.registrant).to eq(existing)
    end
  end

  describe "matching an existing registrant by name" do
    it "matches a person stored under their first name when the registrant types their legal first name" do
      existing = create(:person, first_name: "Bob", legal_first_name: "Robert",
                                 last_name: "Smith", email: "bob@example.com")

      params = base_form_params(first_name: "Robert", last_name: "Smith", email: "bob@example.com")

      expect {
        described_class.call(event: event, registration_form: form, form_params: params)
      }.not_to change(Person, :count)

      expect(EventRegistration.last.registrant).to eq(existing)
    end

    it "matches a person whose email is stored as their secondary email" do
      existing = create(:person, first_name: "Jamie", last_name: "Rivera-Cole",
                                 email: "jamie.work@example.com", email_2: "jamie@example.com")

      params = base_form_params(first_name: "Jamie", last_name: "Rivera-Cole", email: "jamie@example.com")

      expect {
        described_class.call(event: event, registration_form: form, form_params: params)
      }.not_to change(Person, :count)

      expect(EventRegistration.last.registrant).to eq(existing)
    end

    it "matches a person whose email is only on their login" do
      existing = create(:person, user: nil, first_name: "Jamie", last_name: "Rivera-Cole", email: nil)
      create(:user, person: existing, email: "jamie@example.com")

      params = base_form_params(first_name: "Jamie", last_name: "Rivera-Cole", email: "jamie@example.com")

      expect {
        described_class.call(event: event, registration_form: form, form_params: params)
      }.not_to change(Person, :count)

      expect(EventRegistration.last.registrant).to eq(existing)
    end

    it "matches when the registrant types an en dash in a hyphenated last name" do
      existing = create(:person, first_name: "Jamie", last_name: "Rivera-Cole", email: "jamie@example.com")

      params = base_form_params(first_name: "Jamie", last_name: "Rivera\u2013Cole", email: "jamie@example.com")

      expect {
        described_class.call(event: event, registration_form: form, form_params: params)
      }.not_to change(Person, :count)

      expect(EventRegistration.last.registrant).to eq(existing)
    end

    it "reports an already-registered error when a simultaneous submission created the person first" do
      allow(Person).to receive(:create!).and_raise(
        ActiveRecord::RecordNotUnique, "Duplicate entry for key 'people.#{Person::NAME_AND_EMAIL_INDEX}'"
      )

      result = described_class.call(event: event, registration_form: form,
                                    form_params: base_form_params(first_name: "Jamie", last_name: "Rivera-Cole", email: "jamie@example.com"))

      expect(result.success?).to be false
      expect(result.errors).to eq([ "You are already registered for this event." ])
    end

    it "still creates a new person when the email matches but it is a different name" do
      create(:person, first_name: "Bob", last_name: "Smith", email: "shared@example.com")

      params = base_form_params(first_name: "Dana", last_name: "Jones", email: "shared@example.com")

      expect {
        described_class.call(event: event, registration_form: form, form_params: params)
      }.to change(Person, :count).by(1)
    end
  end

  describe "re-submitting the registration form with the same name and email" do
    let(:params) { base_form_params(first_name: "Rae", last_name: "Fox", email: "rae@example.com") }

    it "reuses the same person rather than creating a duplicate" do
      described_class.call(event: event, registration_form: form, form_params: params)

      expect {
        described_class.call(event: event, registration_form: form, form_params: params)
      }.not_to change(Person, :count)

      expect(Person.where(email: "rae@example.com").count).to eq(1)
    end

    it "updates the returning registrant's contact details with the latest answers" do
      existing = create(:person, first_name: "Rae", last_name: "Fox", email: "rae@example.com",
                                 pronouns: "he/him", email_2: "old@example.com")

      described_class.call(event: event, registration_form: form, form_params: params.merge(
        field_id("pronouns") => "they/them",
        field_id("secondary_email") => "rae2@example.com",
        field_id("secondary_email_type") => "Personal"
      ))

      existing.reload
      expect(existing.pronouns).to eq("they/them")
      expect(existing.email_2).to eq("rae2@example.com")
      expect(existing.email_2_type).to eq("personal")
    end

    it "keeps a single event registration but appends a second form submission" do
      described_class.call(event: event, registration_form: form, form_params: params)
      described_class.call(event: event, registration_form: form, form_params: params.merge(field_id("pronouns") => "they/them"))

      person = Person.find_by!(email: "rae@example.com")
      expect(event.event_registrations.where(registrant: person).count).to eq(1)
      expect(person.form_submissions.where(form: form, role: "registration", event: event).count).to eq(2)
    end
  end

  describe "an answer longer than its database column" do
    # `city` (like the other mapped person/address columns) is a varchar(255).
    # A longer answer must surface as a form error, not an ActiveRecord::ValueTooLong
    # 500 that escapes the registration flow.
    let(:params) do
      base_form_params(first_name: "Pat", last_name: "Lee", email: "pat@example.com").merge(
        field_id("mailing_street") => "1 Main St",
        field_id("mailing_city") => "a" * 256,
        field_id("mailing_state") => "CA",
        field_id("mailing_zip") => "90001"
      )
    end

    it "returns a failed result instead of raising" do
      result = nil
      expect {
        result = described_class.call(event: event, registration_form: form, form_params: params)
      }.not_to raise_error

      expect(result.success?).to be false
      expect(result.errors.join).to match(/city.*too long/i)
    end

    it "does not create a registration" do
      expect {
        described_class.call(event: event, registration_form: form, form_params: params)
      }.not_to change(EventRegistration, :count)
    end
  end

  describe "sector tagging" do
    let!(:primary_sector) { create(:sector, name: "Healthcare") }
    let!(:additional_sector) { create(:sector, name: "Education") }

    it "marks the dropdown answer primary and the checkbox answers additional" do
      result = described_class.call(
        event: event,
        registration_form: form,
        form_params: base_form_params(first_name: "Pat", last_name: "Lee", email: "pat@example.com").merge(
          field_id("primary_sector") => primary_sector.id.to_s,
          field_id("additional_sectors") => [ additional_sector.id.to_s ]
        )
      )

      expect(result.success?).to be true
      person = result.event_registration.registrant
      expect(person.sectorable_items.find_by(sector: primary_sector).is_primary).to be true
      expect(person.sectorable_items.find_by(sector: additional_sector).is_primary).to be false
    end

    it "promotes an existing additional sector when later named as primary" do
      person = create(:person, first_name: "Pat", last_name: "Lee", email: "pat@example.com")
      person.sectorable_items.create!(sector: primary_sector, is_primary: false)

      described_class.call(
        event: event,
        registration_form: form,
        form_params: base_form_params(first_name: "Pat", last_name: "Lee", email: "pat@example.com").merge(
          field_id("primary_sector") => primary_sector.id.to_s
        )
      )

      expect(person.sectorable_items.find_by(sector: primary_sector).is_primary).to be true
    end

    it "reassigns the primary but keeps other sectors when only a primary is submitted" do
      person = create(:person, first_name: "Pat", last_name: "Lee", email: "pat@example.com")
      person.sectorable_items.create!(sector: additional_sector, is_primary: true)

      described_class.call(
        event: event,
        registration_form: form,
        form_params: base_form_params(first_name: "Pat", last_name: "Lee", email: "pat@example.com").merge(
          field_id("primary_sector") => primary_sector.id.to_s
        )
      )

      person.reload
      expect(person.sectorable_items.find_by(sector: primary_sector).is_primary).to be true
      expect(person.sectorable_items.find_by(sector: additional_sector).is_primary).to be false
    end

    it "overwrites the person's sectors when both a primary and additional set are submitted" do
      stale = create(:sector, name: "Housing")
      person = create(:person, first_name: "Pat", last_name: "Lee", email: "pat@example.com")
      person.sectorable_items.create!(sector: stale, is_primary: false)

      described_class.call(
        event: event,
        registration_form: form,
        form_params: base_form_params(first_name: "Pat", last_name: "Lee", email: "pat@example.com").merge(
          field_id("primary_sector") => primary_sector.id.to_s,
          field_id("additional_sectors") => [ additional_sector.id.to_s ]
        )
      )

      person.reload
      expect(person.sectors).to contain_exactly(primary_sector, additional_sector)
    end

    it "tags only the registrant, never the organization they named" do
      organization = create(:organization, name: "Helping Hands")

      described_class.call(
        event: event,
        registration_form: form,
        form_params: base_form_params(first_name: "Pat", last_name: "Lee", email: "pat@example.com").merge(
          field_id(FormField::ORGANIZATION_NAME_FIELD_IDENTIFIER) => "Helping Hands",
          field_id("primary_sector") => primary_sector.id.to_s,
          field_id("additional_sectors") => [ additional_sector.id.to_s ]
        )
      )

      expect(Person.find_by(email: "pat@example.com").sectors).to contain_exactly(primary_sector, additional_sector)
      expect(organization.reload.sectorable_items).to be_empty
    end
  end

  describe "age group tagging" do
    let(:age_type) { create(:category_type, name: "AgeRange", published: true) }
    let!(:young) { create(:category, :published, category_type: age_type, name: "3-5") }
    let!(:teen) { create(:category, :published, category_type: age_type, name: "13-17") }

    it "tags primary and additional age groups on the registrant" do
      result = described_class.call(
        event: event,
        registration_form: form,
        form_params: base_form_params(first_name: "Al", last_name: "Ng", email: "al@example.com").merge(
          field_id("primary_age_group") => [ young.id.to_s ],
          field_id("additional_age_groups") => [ teen.id.to_s ]
        )
      )

      expect(result.success?).to be true
      person = result.event_registration.registrant
      expect(person.primary_age_groups).to contain_exactly(young)
      expect(person.additional_age_groups).to contain_exactly(teen)
    end

    it "reassigns the primary but keeps other age groups when only a primary is submitted" do
      person = create(:person, first_name: "Al", last_name: "Ng", email: "al@example.com")
      person.tag_age_groups(primary_ids: [ teen.id ], additional_ids: [])

      described_class.call(
        event: event,
        registration_form: form,
        form_params: base_form_params(first_name: "Al", last_name: "Ng", email: "al@example.com").merge(
          field_id("primary_age_group") => [ young.id.to_s ]
        )
      )

      person.reload
      expect(person.primary_age_groups).to contain_exactly(young)
      expect(person.additional_age_groups).to contain_exactly(teen)
    end

    it "overwrites the person's age groups when both a primary and additional set are submitted" do
      older = create(:category, :published, category_type: age_type, name: "18+")
      person = create(:person, first_name: "Al", last_name: "Ng", email: "al@example.com")
      person.tag_age_groups(primary_ids: [ older.id ], additional_ids: [])

      described_class.call(
        event: event,
        registration_form: form,
        form_params: base_form_params(first_name: "Al", last_name: "Ng", email: "al@example.com").merge(
          field_id("primary_age_group") => [ young.id.to_s ],
          field_id("additional_age_groups") => [ teen.id.to_s ]
        )
      )

      person.reload
      expect(person.primary_age_groups).to contain_exactly(young)
      expect(person.additional_age_groups).to contain_exactly(teen)
    end
  end

  describe "CE credit interest (continuing_education form)" do
    let!(:ce_form) do
      f = FormBuilderService.new(
        name: "Continuing Education Request",
        sections: %i[continuing_education],
        role: "continuing_education"
      ).call
      event.event_forms.create!(form: f, role: "continuing_education")
      f
    end

    def ce_field_id(key)
      ce_form.form_fields.find_by!(field_identifier: key).id.to_s
    end

    def register_with_ce(answer, license: nil, kind: nil, issuing_state: nil, issuing_country: nil, expires_on: nil)
      params = base_form_params(first_name: "Cy", last_name: "Reed", email: "cy@example.com")
      ce_params = {}
      ce_params[ce_field_id(described_class::CE_CREDIT_INTEREST_IDENTIFIER)] = answer unless answer.nil?
      ce_params[ce_field_id(described_class::CE_LICENSE_NUMBER_IDENTIFIER)] = license if license
      ce_params[ce_field_id(described_class::CE_LICENSE_KIND_IDENTIFIER)] = kind if kind
      ce_params[ce_field_id(described_class::CE_LICENSE_ISSUING_STATE_IDENTIFIER)] = issuing_state if issuing_state
      ce_params[ce_field_id(described_class::CE_LICENSE_ISSUING_COUNTRY_IDENTIFIER)] = issuing_country if issuing_country
      ce_params[ce_field_id(described_class::CE_LICENSE_EXPIRES_ON_IDENTIFIER)] = expires_on if expires_on
      described_class.call(event: event, registration_form: form, form_params: params,
                           continuing_education_form: ce_form, continuing_education_params: ce_params)
    end

    it "marks the CE interest question as required" do
      field = ce_form.form_fields.find_by!(field_identifier: described_class::CE_CREDIT_INTEREST_IDENTIFIER)
      expect(field.required).to be(true)
    end

    it "creates a CE registration when answered Yes" do
      result = register_with_ce("Yes")
      expect(result.event_registration.continuing_education_registrations.count).to eq(1)
    end

    it "creates no CE registration when answered No" do
      result = register_with_ce("No")
      expect(result.event_registration.continuing_education_registrations).to be_empty
    end

    it "creates no CE registration when unanswered" do
      result = register_with_ce(nil)
      expect(result.event_registration.continuing_education_registrations).to be_empty
    end

    it "creates a CE registration for an existing registration that answers Yes" do
      person = create(:person, first_name: "Cy", last_name: "Reed", email: "cy@example.com")
      existing = create(:event_registration, event: event, registrant: person)

      result = register_with_ce("Yes")

      expect(result.event_registration).to eq(existing)
      expect(existing.reload.ce_registered?).to be(true)
      expect(existing.continuing_education_registrations.count).to eq(1)
    end

    it "does not duplicate a CE registration when the existing one already has one" do
      person = create(:person, first_name: "Cy", last_name: "Reed", email: "cy@example.com")
      existing = create(:event_registration, event: event, registrant: person)
      license = create(:professional_license, :placeholder, person: person)
      create(:continuing_education_registration, event_registration: existing, professional_license: license)

      register_with_ce("Yes")

      expect(existing.reload.continuing_education_registrations.count).to eq(1)
    end

    it "records the typed license number on the CE registration's license, splitting off a type typed in front" do
      result = register_with_ce("Yes", license: "LMFT 555")
      license = result.event_registration.continuing_education_registrations.first.professional_license
      expect(license).to have_attributes(kind: "LMFT", number: "555")
      expect(license.person).to eq(result.event_registration.registrant)
    end

    it "records the typed license type alongside the number" do
      result = register_with_ce("Yes", license: "555", kind: "LCSW")
      license = result.event_registration.continuing_education_registrations.first.professional_license
      expect(license.kind).to eq("LCSW")
      expect(license.number).to eq("555")
    end

    it "records the license issuing state and expiry when given" do
      result = register_with_ce("Yes", license: "555", issuing_state: "CA", expires_on: "2027-05-31")
      license = result.event_registration.continuing_education_registrations.first.professional_license
      expect(license.issuing_state).to eq("CA")
      expect(license.expires_on).to eq(Date.new(2027, 5, 31))
    end

    it "records the license issuing country when given" do
      result = register_with_ce("Yes", license: "555", issuing_state: "Ontario", issuing_country: "Canada")
      license = result.event_registration.continuing_education_registrations.first.professional_license
      expect(license).to have_attributes(issuing_state: "Ontario", issuing_country: "Canada")
    end

    it "uses a placeholder license when no number is given" do
      result = register_with_ce("Yes")
      expect(result.event_registration.continuing_education_registrations.first.professional_license.number).to be_nil
    end

    it "takes the CE hours from the event" do
      event.update!(ce_hours_offered: 6)
      result = register_with_ce("Yes")
      expect(result.event_registration.continuing_education_registrations.first.hours).to eq(6)
    end

    it "persists the CE answers as a continuing_education submission when answered Yes" do
      register_with_ce("Yes", license: "LMFT 555")
      submission = FormSubmission.find_by(role: "continuing_education", event: event)
      expect(submission).to be_present
      answers = submission.answers_by_identifier
      expect(answers[described_class::CE_CREDIT_INTEREST_IDENTIFIER]).to eq("Yes")
      expect(answers[described_class::CE_LICENSE_NUMBER_IDENTIFIER]).to eq("LMFT 555")
    end

    it "persists the CE interest answer even when answered No" do
      register_with_ce("No")
      submission = FormSubmission.find_by(role: "continuing_education", event: event)
      expect(submission).to be_present
      expect(submission.answers_by_identifier[described_class::CE_CREDIT_INTEREST_IDENTIFIER]).to eq("No")
    end
  end

  describe "Additional forms (multi-select magic question)" do
    let!(:additional_forms_field) do
      field = form.form_fields.create!(
        name: "Do you need either of the following?",
        answer_type: :multi_select_checkbox,
        status: :active,
        position: (form.form_fields.maximum(:position) || 0) + 1,
        required: false,
        field_identifier: described_class::ADDITIONAL_FORMS_IDENTIFIER,
        section: "additional_forms",
        visibility: :always_ask
      )
      [ described_class::ADDITIONAL_FORMS_INVOICE, described_class::ADDITIONAL_FORMS_W9 ].each_with_index do |opt, idx|
        ao = AnswerOption.find_or_create_by!(name: opt) { |a| a.position = idx }
        field.form_field_answer_options.create!(answer_option: ao)
      end
      field
    end

    def register_with_additional_forms(selections)
      params = base_form_params(first_name: "Wendy", last_name: "Nein", email: "wendy@example.com")
      params = params.merge(additional_forms_field.id.to_s => selections) unless selections.nil?
      described_class.call(event: event, registration_form: form, form_params: params)
    end

    it "sets both flags when both options are checked" do
      registration = register_with_additional_forms([ "Invoice", "W-9" ]).event_registration
      expect(registration.invoice_requested).to be true
      expect(registration.w9_requested).to be true
    end

    it "sets only w9_requested when only W-9 is checked" do
      registration = register_with_additional_forms([ "W-9" ]).event_registration
      expect(registration.w9_requested).to be true
      expect(registration.invoice_requested).to be false
    end

    it "sets only invoice_requested when only Invoice is checked" do
      registration = register_with_additional_forms([ "Invoice" ]).event_registration
      expect(registration.invoice_requested).to be true
      expect(registration.w9_requested).to be false
    end

    it "leaves both flags off when nothing is checked" do
      registration = register_with_additional_forms(nil).event_registration
      expect(registration.w9_requested).to be false
      expect(registration.invoice_requested).to be false
    end

    it "turns the flags on for an existing registration that now checks the options" do
      person = create(:person, first_name: "Wendy", last_name: "Nein", email: "wendy@example.com")
      existing = create(:event_registration, event: event, registrant: person,
                                              w9_requested: false, invoice_requested: false)

      result = register_with_additional_forms([ "Invoice", "W-9" ])

      expect(result.event_registration).to eq(existing)
      expect(existing.reload.w9_requested).to be true
      expect(existing.reload.invoice_requested).to be true
    end
  end

  describe "re-registration after cancellation" do
    let(:person) { create(:person, first_name: "Jane", last_name: "Doe", email: "jane@example.com") }
    let!(:cancelled_registration) do
      create(:event_registration, event: event, registrant: person, status: "cancelled")
    end

    it "reactivates a cancelled registration" do
      result = described_class.call(
        event: event,
        registration_form: form,
        form_params: base_form_params(first_name: "Jane", last_name: "Doe", email: "jane@example.com")
      )

      expect(result.success?).to be true
      expect(result.event_registration).to eq(cancelled_registration)
      expect(cancelled_registration.reload.status).to eq("registered")
    end

    it "sends confirmation and FYI notifications on re-registration" do
      expect(NotificationServices::CreateNotification).to receive(:call).with(
        hash_including(kind: :event_registration_confirmation, recipient_role: :person)
      )
      expect(NotificationServices::CreateNotification).to receive(:call).with(
        hash_including(kind: :event_registration_confirmation_fyi, recipient_role: :admin)
      )

      described_class.call(
        event: event,
        registration_form: form,
        form_params: base_form_params(first_name: "Jane", last_name: "Doe", email: "jane@example.com")
      )
    end
  end

  describe "an identical resubmission" do
    let(:params) { base_form_params(first_name: "Jane", last_name: "Doe", email: "jane@example.com") }

    it "returns the saved registration and submission without recording or emailing them again" do
      first = described_class.call(event: event, registration_form: form, form_params: params)

      second = nil
      expect { second = described_class.call(event: event, registration_form: form, form_params: params) }
        .to change(FormSubmission, :count).by(0)
        .and change(Notification, :count).by(0)

      expect(second).to be_success
      expect([ second.event_registration, second.form_submission ]).to eq([ first.event_registration, first.form_submission ])
    end

    it "treats a newly requested scholarship as a change" do
      described_class.call(event: event, registration_form: form, form_params: params)

      expect { described_class.call(event: event, registration_form: form, form_params: params, scholarship_requested: true) }
        .to change(FormSubmission, :count).by(1)
    end

    it "re-registers a registration cancelled since the first submission" do
      first = described_class.call(event: event, registration_form: form, form_params: params)
      first.event_registration.update!(status: "cancelled")

      described_class.call(event: event, registration_form: form, form_params: params)

      expect(first.event_registration.reload.status).to eq("registered")
    end
  end

  describe "duplicate submission for an active registration" do
    let(:person) { create(:person, first_name: "Jane", last_name: "Doe", email: "jane@example.com") }
    let!(:active_registration) do
      create(:event_registration, event: event, registrant: person, scholarship_requested: false)
    end

    def resubmit(scholarship_requested: false)
      described_class.call(
        event: event,
        registration_form: form,
        scholarship_requested: scholarship_requested,
        form_params: base_form_params(first_name: "Jane", last_name: "Doe", email: "jane@example.com")
      )
    end

    def expect_duplicate_notifications(custom_message:)
      expect(NotificationServices::CreateNotification).to receive(:call).with(
        hash_including(kind: :event_registration_duplicate, recipient_role: :person,
                       recipient_email: "jane@example.com", noticeable: active_registration,
                       custom_message: custom_message)
      )
      expect(NotificationServices::CreateNotification).to receive(:call).with(
        hash_including(kind: :event_registration_duplicate_fyi, recipient_role: :admin,
                       noticeable: active_registration, custom_message: custom_message)
      )
    end

    it "sends the registrant and admins duplicate emails, with no change notes when nothing changed" do
      expect_duplicate_notifications(custom_message: nil)

      resubmit
    end

    it "notes a newly requested scholarship" do
      expect_duplicate_notifications(custom_message: "Scholarship now requested")

      resubmit(scholarship_requested: true)
    end

    it "leaves the scholarship off when the registration already requested one" do
      active_registration.update!(scholarship_requested: true)

      expect_duplicate_notifications(custom_message: nil)

      resubmit(scholarship_requested: true)
    end

    it "notes every change the resubmission made" do
      active_registration.update!(expected_payment_method: "Check")
      additional_forms = form.form_fields.create!(
        name: "Additional forms", answer_type: :multi_select_checkbox, status: :active,
        position: form.form_fields.maximum(:position) + 1, required: false, visibility: :always_ask,
        field_identifier: described_class::ADDITIONAL_FORMS_IDENTIFIER, section: "additional_forms"
      )
      params = base_form_params(first_name: "Jane", last_name: "Doe", email: "jane@example.com").merge(
        field_id("payment_method") => "Credit card",
        additional_forms.id.to_s => [ "W-9" ]
      )

      expect_duplicate_notifications(
        custom_message: "Scholarship now requested\nW-9 now requested\nPayment method changed from Check to Credit card"
      )

      described_class.call(event: event, registration_form: form, scholarship_requested: true, form_params: params)
    end

    it "notes answers that differ from the person's previous registration submission" do
      jane = base_form_params(first_name: "Jane", last_name: "Doe", email: "jane@example.com")
      described_class.call(event: event, registration_form: form, form_params: jane.merge(field_id("referral_source") => "A friend"))
      question = form.form_fields.find_by!(field_identifier: "referral_source").name

      expect_duplicate_notifications(custom_message: "#{question}: changed from A friend to Instagram")

      described_class.call(event: event, registration_form: form, form_params: jane.merge(field_id("referral_source") => "Instagram"))
    end
  end

  describe "saving an \"Other\" answer with custom text" do
    let!(:radio_field) do
      field = form.form_fields.create!(
        name: "How did you hear about us?",
        answer_type: :single_select_radio,
        status: :active,
        position: (form.form_fields.maximum(:position) || 0) + 1,
        required: false
      )
      %w[Email Other].each_with_index do |opt, idx|
        ao = AnswerOption.find_or_create_by!(name: opt) { |a| a.position = idx }
        field.form_field_answer_options.create!(answer_option: ao)
      end
      field
    end

    it "stores the folded \"Other: <text>\" value from a radio field" do
      result = described_class.call(
        event: event,
        registration_form: form,
        form_params: base_form_params(first_name: "Jo", last_name: "Vo", email: "jo@example.com").merge(
          radio_field.id.to_s => "Other: a friend told me"
        )
      )

      answer = result.form_submission.form_answers.find_by(form_field: radio_field)
      expect(answer.submitted_answer).to eq("Other: a friend told me")
    end

    it "stores the folded \"Other: <text>\" value alongside other checkbox selections" do
      multi_field = form.form_fields.create!(
        name: "Which topics interest you?",
        answer_type: :multi_select_checkbox,
        status: :active,
        position: (form.form_fields.maximum(:position) || 0) + 1,
        required: false
      )

      result = described_class.call(
        event: event,
        registration_form: form,
        form_params: base_form_params(first_name: "Mo", last_name: "Vo", email: "mo@example.com").merge(
          multi_field.id.to_s => [ "Healing", "Other: poetry therapy" ]
        )
      )

      answer = result.form_submission.form_answers.find_by(form_field: multi_field)
      expect(answer.submitted_answer).to eq("Healing, Other: poetry therapy")
    end
  end

  describe "separate scholarship form submission" do
    let(:scholarship_form) do
      f = create(:form, role: "scholarship")
      event.event_forms.create!(form: f, role: "scholarship")
      f
    end
    let!(:scholarship_field) do
      create(:form_field, form: scholarship_form, answer_type: :free_form_input_paragraph,
             name: "Describe your need", required: false)
    end

    it "persists the scholarship answers as a scholarship-role submission tied to the event" do
      result = described_class.call(
        event: event,
        registration_form: form,
        form_params: base_form_params(first_name: "Sky", last_name: "Need", email: "sky@example.com"),
        scholarship_requested: true,
        scholarship_form: scholarship_form,
        scholarship_params: { scholarship_field.id.to_s => "Our training budget was cut this year." }
      )

      expect(result.success?).to be true
      person = result.event_registration.registrant
      submission = FormSubmission.find_by(person: person, form: scholarship_form, role: "scholarship")
      expect(submission).to be_present
      expect(submission.event).to eq(event)
      expect(submission.form_answers.find_by(form_field: scholarship_field).submitted_answer)
        .to eq("Our training budget was cut this year.")
    end

    it "does not create a scholarship submission when no scholarship was requested" do
      result = described_class.call(
        event: event,
        registration_form: form,
        form_params: base_form_params(first_name: "Plain", last_name: "Reg", email: "plain@example.com")
      )

      person = result.event_registration.registrant
      expect(FormSubmission.where(person: person, role: "scholarship")).to be_empty
    end
  end

  describe "file-upload answers" do
    let!(:upload_field) do
      form.form_fields.create!(name: "Photo of your creation", answer_type: :file_upload,
                               status: :active, position: 999)
    end

    def signed_id_for(fixture, content_type)
      blob = ActiveStorage::Blob.create_and_upload!(
        io: File.open(Rails.root.join("spec/fixtures/files", fixture)),
        filename: fixture, content_type: content_type
      )
      blob.signed_id
    end

    it "attaches the uploaded blob to the answer and stores its filename" do
      params = base_form_params(first_name: "Pat", last_name: "Art", email: "pat@example.com").merge(
        upload_field.id.to_s => signed_id_for("sample.png", "image/png")
      )

      result = described_class.call(event: event, registration_form: form, form_params: params)

      expect(result.success?).to be true
      answer = result.form_submission.form_answers.find_by(form_field: upload_field)
      expect(answer.uploaded_file).to be_attached
      expect(answer.uploaded_file.filename.to_s).to eq("sample.png")
      expect(answer.submitted_answer).to eq("sample.png")
    end

    it "leaves the answer fileless when nothing was uploaded" do
      params = base_form_params(first_name: "No", last_name: "File", email: "nofile@example.com").merge(
        upload_field.id.to_s => ""
      )

      result = described_class.call(event: event, registration_form: form, form_params: params)

      expect(result.success?).to be true
      answer = result.form_submission.form_answers.find_by(form_field: upload_field)
      expect(answer.uploaded_file).to be_nil
      expect(answer.submitted_answer).to eq("")
    end

    # assets.type defaults to "PrimaryAsset", so an unqualified build_asset yields
    # a PrimaryAsset — five image types, no documents — while the form advertises
    # the full Asset list. Every document type it offers has to actually save.
    it "accepts every content type the upload field advertises" do
      expect(FormUploadAsset::ACCEPTED_CONTENT_TYPES).to include("application/pdf")

      params = base_form_params(first_name: "Doc", last_name: "Upload", email: "doc@example.com").merge(
        upload_field.id.to_s => signed_id_for("sample.pdf", "application/pdf")
      )

      result = described_class.call(event: event, registration_form: form, form_params: params)

      expect(result.errors).to be_empty
      answer = result.form_submission.form_answers.find_by(form_field: upload_field)
      expect(answer.uploaded_file.filename.to_s).to eq("sample.pdf")
      expect(answer.asset).to be_a(FormUploadAsset)
    end

    it "rejects a file whose content type Asset does not accept" do
      params = base_form_params(first_name: "Bad", last_name: "Type", email: "bad@example.com").merge(
        upload_field.id.to_s => signed_id_for("sample.txt", "text/plain")
      )

      result = described_class.call(event: event, registration_form: form, form_params: params)

      expect(result.success?).to be false
      expect(Person.find_by(email: "bad@example.com")).to be_nil
    end

    it "rejects a file larger than Asset's maximum" do
      blob = ActiveStorage::Blob.create_and_upload!(
        io: File.open(Rails.root.join("spec/fixtures/files/sample.png")),
        filename: "huge.png", content_type: "image/png"
      )
      blob.update!(byte_size: Asset::MAX_FILE_SIZE + 1)
      params = base_form_params(first_name: "Too", last_name: "Big", email: "big@example.com").merge(
        upload_field.id.to_s => blob.signed_id
      )

      result = described_class.call(event: event, registration_form: form, form_params: params)

      expect(result.success?).to be false
      expect(Person.find_by(email: "big@example.com")).to be_nil
    end

    # A tampered/expired signed id used to reach ActiveStorage's find_signed!,
    # whose InvalidSignature isn't in this service's rescue list — a 500 on a
    # public endpoint.
    it "returns a form error rather than raising when the value isn't a usable signed id" do
      params = base_form_params(first_name: "Bad", last_name: "Id", email: "badid@example.com").merge(
        upload_field.id.to_s => "not-a-signed-id"
      )

      result = described_class.call(event: event, registration_form: form, form_params: params)

      expect(result.success?).to be false
      expect(result.errors.join).to match(/uploaded file/i)
      expect(Person.find_by(email: "badid@example.com")).to be_nil
    end

    # submitted_answer is only a cache of the attachment's name. Each re-submission
    # is its own FormSubmission, so its answer's submitted_answer must equal its own
    # attachment — a writer that skips FormAnswer#sync_uploaded_filename! fails here
    # rather than silently desyncing the two.
    it "keeps each submission's submitted_answer equal to its own attached filename" do
      params = base_form_params(first_name: "Sync", last_name: "Check", email: "sync@example.com")
      in_sync = lambda do |result|
        answer = result.form_submission.form_answers.find_by(form_field: upload_field)
        expect(answer.submitted_answer).to eq(answer.uploaded_file&.filename.to_s)
        result.form_submission
      end

      png = in_sync.call(described_class.call(
        event: event, registration_form: form,
        form_params: params.merge(upload_field.id.to_s => signed_id_for("sample.png", "image/png"))
      ))
      pdf = in_sync.call(described_class.call(
        event: event, registration_form: form,
        form_params: params.merge(upload_field.id.to_s => signed_id_for("sample.pdf", "application/pdf"))
      ))
      blank = in_sync.call(described_class.call(
        event: event, registration_form: form, form_params: params.merge(upload_field.id.to_s => "")
      ))

      expect([ png, pdf, blank ].map(&:id).uniq.size).to eq(3)
      expect(png.form_answers.find_by(form_field: upload_field).submitted_answer).to eq("sample.png")
      expect(pdf.form_answers.find_by(form_field: upload_field).submitted_answer).to eq("sample.pdf")
      expect(blank.form_answers.find_by(form_field: upload_field).submitted_answer).to eq("")
    end

    it "leaves the earlier submission's file intact when a blank re-submission adds a fileless one" do
      params = base_form_params(first_name: "Re", last_name: "Sub", email: "resub@example.com").merge(
        upload_field.id.to_s => signed_id_for("sample.png", "image/png")
      )
      first = described_class.call(event: event, registration_form: form, form_params: params)

      result = described_class.call(event: event, registration_form: form,
                                    form_params: params.merge(upload_field.id.to_s => ""))

      expect(result.success?).to be true
      expect(result.form_submission).not_to eq(first.form_submission)

      original_answer = first.form_submission.form_answers.find_by(form_field: upload_field)
      expect(original_answer.uploaded_file).to be_attached
      expect(original_answer.submitted_answer).to eq("sample.png")

      blank_answer = result.form_submission.form_answers.find_by(form_field: upload_field)
      expect(blank_answer.uploaded_file).to be_nil
      expect(blank_answer.submitted_answer).to eq("")
    end
  end
end
