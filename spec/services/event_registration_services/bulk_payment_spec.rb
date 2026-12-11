require "rails_helper"

RSpec.describe EventRegistrationServices::BulkPayment do
  let(:event) { create(:event, :published, :publicly_visible) }
  let(:form) do
    f = FormBuilderService.new(name: "Bulk Payment", sections: %i[bulk_payment], role: "bulk_payment").call
    event.event_forms.create!(form: f, role: "bulk_payment")
    f
  end

  def field_id(key)
    form.form_fields.find_by!(field_identifier: key).id.to_s
  end

  def base_form_params(overrides = {})
    {
      field_id("first_name") => "Pat",
      field_id("last_name") => "Payer",
      field_id("primary_email") => "pat@example.com",
      field_id("payment_method") => "Check",
      field_id("number_of_attendees") => "3"
    }.merge(overrides)
  end

  describe "change attribution" do
    it "attributes the request's changes to the bulk payment submission" do
      result = described_class.call(event: event, form: form, form_params: base_form_params)

      expect(Current.form_submission_id).to eq(result.form_submission.id)
    end

    it "attributes nothing when the payment fails and rolls back" do
      allow(Quotes::CaptureFromSubmission).to receive(:call).and_raise(ActiveRecord::RecordInvalid.new(Person.new))

      result = described_class.call(event: event, form: form, form_params: base_form_params)

      expect([ result.success?, Current.form_submission_id ]).to eq([ false, nil ])
    end
  end

  describe "an identical resubmission" do
    it "returns the saved submission without recording or emailing it again" do
      first = described_class.call(event: event, form: form, form_params: base_form_params)

      second = nil
      expect { second = described_class.call(event: event, form: form, form_params: base_form_params) }
        .to change(FormSubmission, :count).by(0)
        .and change(Notification, :count).by(0)

      expect(second.form_submission).to eq(first.form_submission)
    end

    it "records a second submission for a different number of attendees" do
      described_class.call(event: event, form: form, form_params: base_form_params)

      expect { described_class.call(event: event, form: form, form_params: base_form_params(field_id("number_of_attendees") => "4")) }
        .to change(FormSubmission, :count).by(1)
    end
  end

  describe "matching the payer" do
    it "reuses an existing person whose email is stored as their secondary email" do
      existing = create(:person, first_name: "Pat", last_name: "Payer", email: "pat.work@example.com", email_2: "pat@example.com")

      result = nil
      expect { result = described_class.call(event: event, form: form, form_params: base_form_params) }
        .not_to change(Person, :count)

      expect(result.form_submission.person).to eq(existing)
    end
  end

  describe "payer phone" do
    it "stores the payer phone as a primary phone contact method on the person" do
      result = described_class.call(
        event: event,
        form: form,
        form_params: base_form_params(field_id("phone") => "555-123-4567")
      )

      expect(result.success?).to be true
      person = result.form_submission.person
      contact = person.contact_methods.find_by(kind: :phone)
      expect(contact).to have_attributes(value: "555-123-4567", primary: true)
      expect(person.phone_number).to eq("555-123-4567")
    end

    it "does not create a phone contact when no payer phone is given" do
      result = described_class.call(
        event: event,
        form: form,
        form_params: base_form_params
      )

      expect(result.success?).to be true
      expect(result.form_submission.person.contact_methods.where(kind: :phone)).to be_empty
    end
  end

  describe "logged-in payer" do
    let(:person) do
      create(:person, first_name: "Logged", last_name: "In",
             user: create(:user, email: "logged.in@example.com"))
    end

    # Logged-in payers don't see the logged_out_only payer fields, so those keys
    # never reach @form_params. Without a backfill the payer's email/name would be
    # missing from the saved form answers even though we know who they are.
    def answer(submission, key)
      field = form.form_fields.find_by!(field_identifier: key)
      submission.form_answers.find_by(form_field: field)&.submitted_answer
    end

    it "saves the payer's email, name, phone, and organization from their profile" do
      person.contact_methods.create!(kind: :phone, value: "555-987-6543", primary: true)
      # Facilitator org wins even though a non-facilitator affiliation is more recent.
      person.affiliations.create!(organization: create(:organization, name: "Acme Co"), type: "facilitator")
      person.affiliations.create!(organization: create(:organization, name: "Other Org"), type: "job", title: "Member")

      result = described_class.call(
        event: event,
        form: form,
        form_params: {
          field_id("payment_method") => "Check",
          field_id("number_of_attendees") => "3"
        },
        person: person
      )

      expect(result.success?).to be true
      submission = result.form_submission
      expect(answer(submission, "primary_email")).to eq("logged.in@example.com")
      expect(answer(submission, "first_name")).to eq("Logged")
      expect(answer(submission, "last_name")).to eq("In")
      expect(answer(submission, "phone")).to eq("555-987-6543")
      expect(answer(submission, "organization_name")).to eq("Acme Co")
    end

    it "falls back to the most recent active org when the payer has no facilitator affiliation" do
      person.affiliations.create!(organization: create(:organization, name: "Older Org"),
                                  type: "job", title: "Member", updated_at: 2.days.ago)
      person.affiliations.create!(organization: create(:organization, name: "Newer Org"),
                                  type: "job", title: "Member", updated_at: 1.day.ago)

      result = described_class.call(
        event: event,
        form: form,
        form_params: {
          field_id("payment_method") => "Check",
          field_id("number_of_attendees") => "3"
        },
        person: person
      )

      expect(answer(result.form_submission, "organization_name")).to eq("Newer Org")
    end

    it "does not rewrite the payer's existing phone contact when backfilling" do
      contact = person.contact_methods.create!(
        kind: :phone, value: "555-987-6543", primary: true, contact_type: "work"
      )

      described_class.call(
        event: event,
        form: form,
        form_params: {
          field_id("payment_method") => "Check",
          field_id("number_of_attendees") => "3"
        },
        person: person
      )

      expect(contact.reload).to have_attributes(contact_type: "work", value: "555-987-6543")
      expect(person.contact_methods.where(kind: :phone).count).to eq(1)
    end

    it "does not overwrite a payer field that was submitted" do
      result = described_class.call(
        event: event,
        form: form,
        form_params: {
          field_id("primary_email") => "typed@example.com",
          field_id("payment_method") => "Check",
          field_id("number_of_attendees") => "3"
        },
        person: person
      )

      expect(answer(result.form_submission, "primary_email")).to eq("typed@example.com")
    end
  end

  describe "notifications" do
    it "sends the payer confirmation and the staff FYI" do
      expect(NotificationServices::CreateNotification).to receive(:call).with(
        hash_including(kind: :bulk_payment_confirmation, recipient_role: :person)
      )
      expect(NotificationServices::CreateNotification).to receive(:call).with(
        hash_including(kind: :bulk_payment_confirmation_fyi, recipient_role: :admin)
      )

      described_class.call(event: event, form: form, form_params: base_form_params)
    end
  end
end
