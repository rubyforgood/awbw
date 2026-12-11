require "rails_helper"

RSpec.describe PublicFormSubmission do
  let(:form) { create(:form, slug: "volunteer-interest", published: true) }

  let!(:first_name_field) { create(:form_field, form: form, name: "First name", field_identifier: "first_name") }
  let!(:last_name_field)  { create(:form_field, form: form, name: "Last name", field_identifier: "last_name") }
  let!(:email_field)      { create(:form_field, form: form, name: "Email", field_identifier: "primary_email") }
  let!(:question_field)   { create(:form_field, form: form, name: "Why do you want to volunteer?") }

  def params_for(first: "Sam", last: "Rivera", email: "sam@example.com", answer: "I care.")
    {
      first_name_field.id.to_s => first,
      last_name_field.id.to_s => last,
      email_field.id.to_s => email,
      question_field.id.to_s => answer
    }
  end

  describe "on-demand training registration" do
    let(:form) { create(:form, slug: "collab-on-demand", published: true, role: "registration") }
    let!(:training) do
      create(:event, :published, facilitator_training: true, on_demand: true,
             title: "On-Demand Facilitator Training", start_date: 2.months.ago, end_date: 10.months.from_now)
    end

    it "registers the person for the current on-demand facilitator training and stamps the event" do
      result = nil
      expect { result = described_class.call(form: form, form_params: params_for) }
        .to change(EventRegistration, :count).by(1)

      registration = EventRegistration.last
      expect(registration.event).to eq(training)
      expect(registration.registrant).to eq(result.person)
      expect(registration.status).to eq("registered")
      expect(result.form_submission.event).to eq(training)
    end

    { "registered" => "registered", "attended" => "attended", "cancelled" => "registered" }.each do |before, after|
      it "reuses an existing #{before} registration, leaving it #{after}" do
        person = create(:person, user: nil, first_name: "Sam", last_name: "Rivera", email: "sam@example.com")
        existing = create(:event_registration, event: training, registrant: person, status: before)

        expect { described_class.call(form: form, form_params: params_for) }
          .not_to change(EventRegistration, :count)

        expect(existing.reload.status).to eq(after)
      end
    end

    context "when the submitted organization matches" do
      let!(:org) { create(:organization, name: "Helping Hands") }
      let!(:org_name_field) { create(:form_field, form: form, field_identifier: "organization_name") }
      let!(:org_position_field) { create(:form_field, form: form, field_identifier: "organization_position") }

      def org_params
        params_for.merge(org_name_field.id.to_s => "Helping Hands", org_position_field.id.to_s => "Counselor")
      end

      it "links the organization to the on-demand registration, pinned to the submission" do
        result = described_class.call(form: form, form_params: org_params)

        link = EventRegistration.find_by!(event: training, registrant: result.person).event_registration_organizations.sole
        expect(link.organization).to eq(org)
        expect(link.form_submission).to eq(result.form_submission)
      end

      it "ties the job affiliation to the on-demand registration, and the facilitator one once attended" do
        result = described_class.call(form: form, form_params: org_params)

        registration = EventRegistration.find_by!(event: training, registrant: result.person)
        affiliations = result.person.affiliations.where(organization: org)
        expect(affiliations.pluck(:title, :event_registration_id)).to contain_exactly([ "Counselor", registration.id ])

        registration.update!(status: "attended")
        expect(affiliations.map { |a| [ a.display_title, a.event_registration_id ] })
          .to contain_exactly([ "Counselor", registration.id ], [ "Facilitator", registration.id ])
      end
    end

    it "quietly skips when no current on-demand training exists" do
      training.update!(published: false)

      expect { described_class.call(form: form, form_params: params_for) }
        .not_to change(EventRegistration, :count)
    end

    it "rejects a blank-identity submission rather than recording it anonymously" do
      result = nil
      expect { result = described_class.call(form: form, form_params: params_for(first: "", last: "", email: "")) }
        .to change(FormSubmission, :count).by(0)
        .and change(EventRegistration, :count).by(0)

      expect(result.success?).to be(false)
      expect(result.errors).to include(PublicFormSubmission::IDENTITY_REQUIRED_MESSAGE)
    end

    it "does not register submissions to non-registration forms" do
      plain = create(:form, slug: "plain", published: true)
      field = create(:form_field, form: plain, field_identifier: "first_name")
      last = create(:form_field, form: plain, field_identifier: "last_name")
      email = create(:form_field, form: plain, field_identifier: "primary_email")

      expect {
        described_class.call(form: plain, form_params: { field.id.to_s => "Sam", last.id.to_s => "Rivera", email.id.to_s => "sam@example.com" })
      }.not_to change(EventRegistration, :count)
    end
  end

  it "creates a person, submission, and answers" do
    result = nil
    expect { result = described_class.call(form: form, form_params: params_for) }
      .to change(Person, :count).by(1)
      .and change(FormSubmission, :count).by(1)

    expect(result.success?).to be(true)
    expect(result.person.email).to eq("sam@example.com")
    expect(result.form_submission.role).to eq("public")
    expect(result.form_submission.event).to be_nil

    answer = result.form_submission.form_answers.find_by(form_field: question_field)
    expect(answer.submitted_answer).to eq("I care.")
  end

  it "persists an associated event when provided" do
    event = create(:event)

    result = described_class.call(form: form, form_params: params_for, event: event)

    expect(result.success?).to be(true)
    expect(result.form_submission.event).to eq(event)
  end

  describe "scholarship recipient survey completion" do
    let(:event) { create(:event, cost_cents: 2000) }
    let(:survey_form) { create(:form, role: "recipient_survey", slug: "scholarship-survey", published: true) }
    let(:first_field) { create(:form_field, form: survey_form, field_identifier: "first_name") }
    let(:last_field)  { create(:form_field, form: survey_form, field_identifier: "last_name") }
    let(:email_field) { create(:form_field, form: survey_form, field_identifier: "primary_email") }

    it "stamps post_survey_completed_at on the matching scholarship registration" do
      person = create(:person, first_name: "Taylor", last_name: "Swift", email: "taylor@example.com")
      registration = create(:event_registration, event: event, registrant: person)
      scholarship = create(:scholarship, recipient: person, amount_cents: 2000)
      create(:allocation, source: scholarship, allocatable: registration, amount: 2000)

      survey_params = {
        first_field.id.to_s => "Taylor",
        last_field.id.to_s => "Swift",
        email_field.id.to_s => "taylor@example.com"
      }

      result = described_class.call(form: survey_form, form_params: survey_params, event: event)

      expect(result.success?).to be(true)
      expect(registration.reload.post_survey_completed?).to be(true)
    end

    # The dollars stay on the source registration, but the recipient responds to
    # the award — and fills its survey — from whichever ticket they now hold.
    it "stamps a transferred-in registration whose award sits on the source" do
      person = create(:person, first_name: "Rowan", last_name: "Okafor", email: "rowan@example.com")
      source = create(:event_registration, registrant: person, status: "transferred_out")
      registration = create(:event_registration, event: event, registrant: person,
        transferred_from_registration: source)
      scholarship = create(:scholarship, recipient: person, amount_cents: 2000)
      create(:allocation, source: scholarship, allocatable: source, amount: 1000)

      survey_params = {
        first_field.id.to_s => "Rowan",
        last_field.id.to_s => "Okafor",
        email_field.id.to_s => "rowan@example.com"
      }

      result = described_class.call(form: survey_form, form_params: survey_params, event: event)

      expect(result.success?).to be(true)
      expect(registration.reload.post_survey_completed?).to be(true)
    end
  end

  it "reuses an existing person matched on first name + last name + email" do
    existing = create(:person, first_name: "Sam", last_name: "Rivera", email: "sam@example.com")

    expect { described_class.call(form: form, form_params: params_for) }
      .to change(Person, :count).by(0)
      .and change(FormSubmission, :count).by(1)

    expect(FormSubmission.last.person).to eq(existing)
  end

  # Two submissions at once each took a shared lock on the person (inserting rows
  # that reference them) and then waited on the other's to update them: a deadlock.
  it "row-locks a matched person before inserting anything that references them" do
    existing = create(:person, first_name: "Sam", last_name: "Rivera", email: "sam@example.com")
    statements = []
    callback = ->(*, payload) { statements << payload[:sql] }

    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
      described_class.call(form: form, form_params: params_for)
    end

    lock = statements.index { |sql| sql.match?(/FROM `people`.*`people`.`id` = #{existing.id}.*FOR UPDATE/m) }
    first_insert = statements.index { |sql| sql.start_with?("INSERT") }
    expect(lock).to be < first_insert
  end

  it "creates a new person when the email and last name match but the first name doesn't" do
    existing = create(:person, first_name: "Alex", last_name: "Rivera", email: "sam@example.com")

    expect { described_class.call(form: form, form_params: params_for) }.to change(Person, :count).by(1)

    expect(FormSubmission.last.person).not_to eq(existing)
  end

  it "reuses an existing person whose legal first name matches the submitted first name" do
    existing = create(:person, first_name: "Alex", legal_first_name: "Sam", last_name: "Rivera", email: "sam@example.com")

    expect { described_class.call(form: form, form_params: params_for) }.not_to change(Person, :count)

    expect(FormSubmission.last.person).to eq(existing)
  end

  it "reuses an existing person whose email is only on their login" do
    existing = create(:person, user: nil, first_name: "Sam", last_name: "Rivera", email: nil)
    create(:user, person: existing, email: "sam@example.com")

    expect { described_class.call(form: form, form_params: params_for) }.not_to change(Person, :count)

    expect(FormSubmission.last.person).to eq(existing)
  end

  it "attributes the request's changes to the submission" do
    result = described_class.call(form: form, form_params: params_for)

    expect(Current.form_submission_id).to eq(result.form_submission.id)
  end

  it "attributes nothing when the submission fails and rolls back" do
    allow(Quotes::CaptureFromSubmission).to receive(:call).and_raise(ActiveRecord::RecordInvalid.new(Person.new))

    result = described_class.call(form: form, form_params: params_for)

    expect([ result.success?, Current.form_submission_id ]).to eq([ false, nil ])
  end

  it "reports an already-submitted error when a simultaneous submission created the person first" do
    allow(Person).to receive(:create!).and_raise(
      ActiveRecord::RecordNotUnique, "Duplicate entry for key 'people.#{Person::NAME_AND_EMAIL_INDEX}'"
    )

    result = described_class.call(form: form, form_params: params_for)

    expect(result.success?).to be false
    expect(result.errors).to eq([ PublicFormSubmission::ALREADY_SUBMITTED_MESSAGE ])
  end

  describe "person profile & contact capture (parity with the event registration form)" do
    let!(:pronouns_field)      { create(:form_field, form: form, name: "Pronouns", field_identifier: "pronouns") }
    let!(:pronunciation_field) { create(:form_field, form: form, name: "Name pronunciation", field_identifier: "pronunciation") }
    let!(:nickname_field)      { create(:form_field, form: form, name: "Nickname", field_identifier: "nickname") }
    let!(:email_type_field)    { create(:form_field, form: form, name: "Email type", field_identifier: "primary_email_type") }
    let!(:email_2_field)       { create(:form_field, form: form, name: "Secondary email", field_identifier: "secondary_email") }
    let!(:email_2_type_field)  { create(:form_field, form: form, name: "Secondary email type", field_identifier: "secondary_email_type") }
    let!(:phone_field)         { create(:form_field, form: form, name: "Phone", field_identifier: "phone") }
    let!(:phone_type_field)    { create(:form_field, form: form, name: "Phone type", field_identifier: "phone_type") }
    let!(:street_field)        { create(:form_field, form: form, name: "Street", field_identifier: "mailing_street") }
    let!(:city_field)          { create(:form_field, form: form, name: "City", field_identifier: "mailing_city") }
    let!(:state_field)         { create(:form_field, form: form, name: "State", field_identifier: "mailing_state") }
    let!(:zip_field)           { create(:form_field, form: form, name: "Zip", field_identifier: "mailing_zip") }
    let!(:racial_field)        { create(:form_field, form: form, name: "Identity", field_identifier: "racial_ethnic_identity") }

    def contact_params(overrides = {})
      params_for.merge(
        pronouns_field.id.to_s => "they/them",
        pronunciation_field.id.to_s => "SAM ree-VEH-ra",
        email_type_field.id.to_s => "Work",
        email_2_field.id.to_s => "sam2@example.com",
        email_2_type_field.id.to_s => "Work",
        phone_field.id.to_s => "555-1212",
        phone_type_field.id.to_s => "Work",
        street_field.id.to_s => "1 Main St",
        city_field.id.to_s => "Austin",
        state_field.id.to_s => "TX",
        zip_field.id.to_s => "78701",
        racial_field.id.to_s => "Prefer to self-describe"
      ).merge(overrides)
    end

    it "captures profile and contact fields onto a newly created person" do
      person = described_class.call(form: form, form_params: contact_params).person

      expect(person.pronouns).to eq("they/them")
      expect(person.pronunciation).to eq("SAM ree-VEH-ra")
      expect(person.email_type).to eq("work")
      expect(person.email_2).to eq("sam2@example.com")
      expect(person.email_2_type).to eq("work")
      expect(person.racial_ethnic_identity).to eq("Prefer to self-describe")
      expect(person.phone_number).to eq("555-1212")

      address = person.addresses.find_by(primary: true)
      expect(address.city).to eq("Austin")
      expect(address.street_address).to eq("1 Main St")
    end

    it "overwrites the same fields on an existing matched person, but never on a blank answer" do
      existing = create(:person, first_name: "Sam", last_name: "Rivera", email: "sam@example.com",
                         pronouns: "she/her", email_2: "old@example.com", racial_ethnic_identity: "Kept")

      described_class.call(form: form, form_params: contact_params(racial_field.id.to_s => ""))
      existing.reload

      expect(existing.pronouns).to eq("they/them")
      expect(existing.email_2).to eq("sam2@example.com")
      expect(existing.phone_number).to eq("555-1212")
      expect(existing.racial_ethnic_identity).to eq("Kept")
    end

    it "stores a legacy nickname answer without changing the person's names" do
      person = described_class.call(form: form, form_params: contact_params(nickname_field.id.to_s => "Sammy")).person

      expect([ person.first_name, person.legal_first_name ]).to eq([ "Sam", nil ])
    end

    it "saves a legal first name answer onto the person" do
      legal_field = create(:form_field, form: form, name: "Legal first name", field_identifier: "legal_first_name")

      person = described_class.call(form: form, form_params: contact_params(legal_field.id.to_s => "Samantha")).person

      expect(person.first_name).to eq("Sam")
      expect(person.legal_first_name).to eq("Samantha")
    end

    it "leaves the legal first name blank when it matches the first name, ignoring case" do
      legal_field = create(:form_field, form: form, name: "Legal first name", field_identifier: "legal_first_name")

      person = described_class.call(form: form, form_params: contact_params(legal_field.id.to_s => "sam")).person

      expect(person.first_name).to eq("Sam")
      expect(person.legal_first_name).to be_nil
    end

    it "ignores surrounding and repeated whitespace when comparing the two names" do
      legal_field = create(:form_field, form: form, name: "Legal first name", field_identifier: "legal_first_name")
      existing = create(:person, first_name: "Mary Ann", last_name: "Rivera", email: "sam@example.com")
      params = contact_params(first_name_field.id.to_s => "Mary Ann", legal_field.id.to_s => "  mary   ann\n")

      described_class.call(form: form, form_params: params)

      expect(existing.reload.legal_first_name).to be_nil
    end

    it "uses a legal first name as the first name when the form asks only for that, without repeating it" do
      first_name_field.destroy!
      legal_field = create(:form_field, form: form, name: "Legal first name", field_identifier: "legal_first_name")

      person = described_class.call(form: form.reload, form_params: contact_params(legal_field.id.to_s => "Samantha")).person

      expect(person).to have_attributes(first_name: "Samantha", legal_first_name: nil)
    end

    it "keeps an existing person's legal first name when the answer matches their first name" do
      legal_field = create(:form_field, form: form, name: "Legal first name", field_identifier: "legal_first_name")
      existing = create(:person, first_name: "Sam", legal_first_name: "Samuel", last_name: "Rivera", email: "sam@example.com")

      described_class.call(form: form, form_params: contact_params(legal_field.id.to_s => "Sam"))

      expect(existing.reload.legal_first_name).to eq("Samuel")
    end

    it "swaps in a returning person's new preferred name, keeping the old one as their other first name" do
      legal_field = create(:form_field, form: form, name: "Other first name", field_identifier: "legal_first_name")
      existing = create(:person, first_name: "Samantha", last_name: "Rivera", email: "sam@example.com")

      described_class.call(form: form, form_params: contact_params(legal_field.id.to_s => "Samantha"))

      expect(FormSubmission.last.person).to eq(existing)
      expect(existing.reload).to have_attributes(first_name: "Sam", legal_first_name: "Samantha")
    end

    it "overwrites the legal first name of an existing matched person" do
      legal_field = create(:form_field, form: form, name: "Legal first name", field_identifier: "legal_first_name")
      existing = create(:person, first_name: "Sam", legal_first_name: "Old", last_name: "Rivera", email: "sam@example.com")

      described_class.call(form: form, form_params: contact_params(legal_field.id.to_s => "Samantha"))

      expect(existing.reload.legal_first_name).to eq("Samantha")
    end
  end

  describe "organization capture (parity with the event registration form)" do
    let!(:org) { create(:organization, name: "Helping Hands") }
    let!(:org_name_field)     { create(:form_field, form: form, name: "Organization", field_identifier: "organization_name") }
    let!(:org_position_field) { create(:form_field, form: form, name: "Position", field_identifier: "organization_position") }
    let!(:org_website_field)  { create(:form_field, form: form, name: "Website", field_identifier: "organization_website") }
    let!(:org_type_field)     { create(:form_field, form: form, name: "Type", field_identifier: "organization_type") }
    let!(:org_city_field)     { create(:form_field, form: form, name: "Org city", field_identifier: "organization_city") }
    let!(:org_state_field)    { create(:form_field, form: form, name: "Org state", field_identifier: "organization_state") }

    def org_params(overrides = {})
      params_for.merge(
        org_name_field.id.to_s => "Helping Hands",
        org_position_field.id.to_s => "Counselor",
        org_website_field.id.to_s => "https://helpinghands.org",
        org_type_field.id.to_s => "Nonprofit",
        org_city_field.id.to_s => "Austin",
        org_state_field.id.to_s => "TX"
      ).merge(overrides)
    end

    it "matches the org by name, syncs its profile and address, adds a job affiliation, and links it to the submission" do
      result = described_class.call(form: form, form_params: org_params)
      org.reload

      expect(org.website_url).to eq("https://helpinghands.org")
      expect(org.organization_type).to eq("Nonprofit")
      expect(org.addresses.find_by(city: "Austin")).to be_present
      expect(result.person.affiliations.where(organization: org).map(&:display_title)).to contain_exactly("Counselor")
      expect(result.form_submission.reload.linked_organizations).to include(org)
    end

    it "records the form answer behind an org-type 'Other'" do
      result = described_class.call(form: form, form_params: org_params(org_type_field.id.to_s => "Other: Mobile clinic"))

      response = org.reload.other_responses.sole
      expect(response.source_form_answer.form_submission).to eq(result.form_submission)
    end

    it "records the form answer behind an agreement's org-type 'Other'" do
      form.update!(role: "reinstatement")

      result = described_class.call(form: form, form_params: org_params(org_type_field.id.to_s => "Other: Mobile clinic"))

      response = org.reload.other_responses.sole
      expect(response.source_form_answer.form_submission).to eq(result.form_submission)
    end

    # Latest valid answer wins on an ordinary form, the same as the person's own fields.
    it "replaces the organization's saved website with the latest answer on an ordinary form" do
      org.update!(website_url: "https://old.example")

      described_class.call(form: form, form_params: org_params)

      expect(org.reload.website_url).to eq("https://helpinghands.org")
    end

    it "never creates an organization from an unmatched name — it's left for an admin" do
      expect {
        described_class.call(form: form, form_params: org_params(org_name_field.id.to_s => "Ghost Org"))
      }.not_to change(Organization, :count)
    end

    # Being a facilitator is conferred by a training or an agreement, never by an
    # ordinary form — which has no event, so it can't be a training.
    it "adds no facilitator affiliation on a non-agreement form" do
      result = described_class.call(form: form, form_params: org_params)

      expect(result.person.affiliations.where(organization: org).map(&:display_title)).not_to include("Facilitator")
    end

    context "on an agreement form" do
      let!(:other_org) { create(:organization, name: "Old Place") }

      it "runs the reinstatement scenario: a Facilitator affiliation dated to the submission, other orgs untouched" do
        form.update!(role: "reinstatement")
        person = create(:person, user: nil, first_name: "Sam", last_name: "Rivera", email: "sam@example.com")
        old_affiliation = create(:affiliation, person: person, organization: other_org, type: "facilitator")

        result = described_class.call(form: form, form_params: org_params)
        submission_date = result.form_submission.submitted_on

        affiliations = person.reload.affiliations.where(organization: org)
        expect(affiliations.map { |a| [ a.display_title, a.start_date ] })
          .to contain_exactly([ "Counselor", nil ], [ "Facilitator", submission_date ])
        expect(old_affiliation.reload.end_date).to be_nil
      end

      it "adds a new Facilitator affiliation beside an ended one at the same org, leaving the ended one as history" do
        form.update!(role: "reinstatement")
        person = create(:person, user: nil, first_name: "Sam", last_name: "Rivera", email: "sam@example.com")
        ended = create(:affiliation, person: person, organization: org, type: "facilitator",
                                     start_date: Date.new(2020, 1, 1), end_date: Date.new(2023, 6, 30))

        result = described_class.call(form: form, form_params: org_params)

        expect(ended.reload.end_date).to eq(Date.new(2023, 6, 30))
        expect(person.affiliations.facilitators.where(organization: org).pluck(:start_date))
          .to contain_exactly(Date.new(2020, 1, 1), result.form_submission.submitted_on)
      end

      it "dates a reinstatement submitted on a Pacific evening to that Pacific day" do
        form.update!(role: "reinstatement")
        person = create(:person, user: nil, first_name: "Sam", last_name: "Rivera", email: "sam@example.com")

        travel_to Time.find_zone(Event::PROGRAM_ZONE).local(2026, 11, 30, 21) do
          described_class.call(form: form, form_params: org_params)
        end

        expect(person.reload.affiliations.facilitators.find_by(organization: org).start_date).to eq(Date.new(2026, 11, 30))
      end

      it "confers no facilitator affiliation on an on-demand agreement, since only attendance does" do
        form.update!(role: "registration")

        result = described_class.call(form: form, form_params: org_params)

        expect(result.person.affiliations.where(organization: org).map(&:type)).to all(eq("job"))
      end

      it "overwrites the organization's saved profile with the latest answer" do
        form.update!(role: "reinstatement")
        org.update!(website_url: "https://old.example")

        described_class.call(form: form, form_params: org_params)

        expect(org.reload.website_url).to eq("https://helpinghands.org")
      end
    end
  end

  it "sends a confirmation to the submitter and an FYI to admin" do
    expect { described_class.call(form: form, form_params: params_for) }
      .to change { Notification.where(kind: "form_submission_confirmation").count }.by(1)
      .and change { Notification.where(kind: "form_submission_confirmation_fyi").count }.by(1)

    confirmation = Notification.find_by(kind: "form_submission_confirmation")
    expect(confirmation.recipient_email).to eq("sam@example.com")
    expect(confirmation.recipient_role).to eq("person")
  end

  describe "an identical resubmission" do
    it "returns the saved submission without recording or emailing it again" do
      first = described_class.call(form: form, form_params: params_for)

      second = nil
      expect { second = described_class.call(form: form, form_params: params_for) }
        .to change(FormSubmission, :count).by(0)
        .and change(Notification, :count).by(0)

      expect(second).to be_success
      expect(second.form_submission).to eq(first.form_submission)
    end

    it "records a second submission when an answer changed" do
      described_class.call(form: form, form_params: params_for)

      expect { described_class.call(form: form, form_params: params_for(answer: "I really care.")) }
        .to change(FormSubmission, :count).by(1)
    end

    it "records an answer changed back to what it was two submissions ago" do
      [ "I care.", "I really care." ].each { |answer| described_class.call(form: form, form_params: params_for(answer: answer)) }

      expect { described_class.call(form: form, form_params: params_for(answer: "I care.")) }
        .to change(FormSubmission, :count).by(1)
    end

    it "records a second submission once the resubmit window has passed" do
      described_class.call(form: form, form_params: params_for)

      travel(IdenticalResubmission::WINDOW + 1.minute) do
        expect { described_class.call(form: form, form_params: params_for) }.to change(FormSubmission, :count).by(1)
      end
    end

    it "records every anonymous submission" do
      form.update!(anonymous: true)
      anonymous = params_for(first: "", last: "", email: "")

      expect { 2.times { described_class.call(form: form, form_params: anonymous) } }
        .to change(FormSubmission, :count).by(2)
    end
  end

  context "on a form not set to anonymous" do
    it "rejects every submission when the form doesn't ask name and email" do
      [ first_name_field, last_name_field, email_field ].each(&:destroy!)

      result = described_class.call(form: form.reload, form_params: { question_field.id.to_s => "I care." })

      expect(result.success?).to be(false)
      expect(FormSubmission.count).to eq(0)
    end

    {
      "a blank name and email" => { first: "", last: "", email: "" },
      "a missing email" => { email: "" },
      "a missing first name" => { first: "" }
    }.each do |label, blanks|
      it "rejects #{label} rather than recording it anonymously" do
        result = nil
        expect { result = described_class.call(form: form, form_params: params_for(**blanks)) }
          .not_to change(FormSubmission, :count)

        expect(result.success?).to be(false)
        expect(result.errors).to include(described_class::IDENTITY_REQUIRED_MESSAGE)
      end
    end
  end

  context "when identity is left blank on an anonymous form" do
    before { form.update!(anonymous: true) }

    it "records a person-less submission when identity is blank" do
      result = nil
      expect { result = described_class.call(form: form, form_params: params_for(first: "", last: "", email: "")) }
        .to change(FormSubmission, :count).by(1)
        .and change(Person, :count).by(0)

      expect(result.success?).to be(true)
      expect(result.form_submission.person).to be_nil
      expect(result.form_submission).to be_anonymous
      expect(result.form_submission.form_answers.find_by(form_field: question_field).submitted_answer).to eq("I care.")
    end

    it "still builds a person when the respondent chooses to identify" do
      result = nil
      expect { result = described_class.call(form: form, form_params: params_for) }
        .to change(Person, :count).by(1)

      expect(result.form_submission.person.email).to eq("sam@example.com")
    end

    it "skips the submitter confirmation but still sends the admin FYI for an anonymous submission" do
      expect { described_class.call(form: form, form_params: params_for(first: "", last: "", email: "")) }
        .to change { Notification.where(kind: "form_submission_confirmation").count }.by(0)
        .and change { Notification.where(kind: "form_submission_confirmation_fyi").count }.by(1)
    end
  end

  context "on an anonymous form" do
    before { form.update!(anonymous: true) }

    it "credits the respondent who gives first name, last name, and email" do
      result = described_class.call(form: form, form_params: params_for)

      expect(result.form_submission.person.email).to eq("sam@example.com")
    end

    it "credits an existing person matched on all three" do
      existing = create(:person, user: nil, first_name: "Sam", last_name: "Rivera", email: "sam@example.com")

      expect(described_class.call(form: form, form_params: params_for).form_submission.person).to eq(existing)
    end

    {
      "only first and last name" => { email: "" },
      "only an email" => { first: "", last: "" },
      "an email and last name but no first name" => { first: "" }
    }.each do |label, blanks|
      it "records #{label} anonymously, without touching the matching person" do
        existing = create(:person, user: nil, first_name: "Sam", last_name: "Rivera", email: "sam@example.com")

        result = nil
        expect { result = described_class.call(form: form, form_params: params_for(**blanks)) }
          .not_to change(Person, :count)

        expect(result.form_submission.person).to be_nil
        expect(existing.form_submissions.count).to eq(0)
      end
    end

    it "applies the same rule to logged-out-only name and email questions" do
      [ first_name_field, last_name_field, email_field ].each { |field| field.update!(visibility: :logged_out_only) }

      expect(described_class.call(form: form, form_params: params_for(email: "")).form_submission.person).to be_nil
      expect(described_class.call(form: form, form_params: params_for).form_submission.person).to be_present
    end

    it "records no completion — a public link has no registrant to mark done" do
      expect { described_class.call(form: form, form_params: params_for(email: "")) }
        .not_to change(FormCompletion, :count)
    end
  end

  it "subscribes the submitter to News, sourced to the form, when the consent question is answered" do
    news = create(:topic_subscription_type, name: "News")
    consent_field = create(:form_field, form: form, name: "Email me updates",
                           answer_type: :multi_select_checkbox, field_identifier: "communication_consent")
    params = params_for.merge(consent_field.id.to_s => [ "Yes, keep me posted" ])

    result = described_class.call(form: form, form_params: params)

    subscription = result.person.topic_subscriptions.active.for_topic_type(news).sole
    expect(subscription.source).to include(form.display_name)
  end

  it "saves a quote-field answer as an unpublished quote sourced from the submission" do
    quote_field = create(:form_field, form: form, name: "Share a quote", field_identifier: "quote")
    params = params_for.merge(quote_field.id.to_s => "This place changed my life")

    expect { described_class.call(form: form, form_params: params) }.to change(Quote, :count).by(1)

    submission = FormSubmission.last
    quote = submission.quotes.sole
    expect(quote.body).to eq("This place changed my life")
    expect(quote).not_to be_published
    expect(quote.author_credit).to eq("Anonymous")
  end

  it "captures a sector 'Other' answer as an OtherResponse, like the other submission paths" do
    sector_field = create(:form_field, form: form, name: "Who do you serve?",
                          answer_type: :multi_select_checkbox, field_identifier: "additional_sectors")
    params = params_for.merge(sector_field.id.to_s => [ "Other: Equine therapy" ])

    result = described_class.call(form: form, form_params: params)

    response = result.person.other_responses.sole
    expect([ response.field_identifier, response.text, response.kind ])
      .to eq([ "additional_sectors", "Equine therapy", "sector" ])
  end
end
