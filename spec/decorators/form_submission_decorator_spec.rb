require "rails_helper"

RSpec.describe FormSubmissionDecorator do
  describe "#payer_name / #payer_email" do
    before { allow(Draper::ViewContext.current.send(:view_context)).to receive(:allowed_to?).with(:full_name?, anything).and_return(false) }

    it "uses the linked person's account, preferring the account email" do
      user = build(:user, email: "priya@example.com")
      person = build(:person, first_name: "Priya", last_name: "Patel", user: user, email: "typed@example.com")
      submission = build(:form_submission, person: person).decorate

      expect(submission.payer_name).to eq(person.name)
      expect(submission.payer_email).to eq("priya@example.com")
    end

    it "falls back to the submitted answers for an account-less payer" do
      submission = create(:form_submission, person: nil, role: "bulk_payment")
      first = create(:form_field, form: submission.form, field_identifier: "first_name", name: "First name")
      last = create(:form_field, form: submission.form, field_identifier: "last_name", name: "Last name")
      email = create(:form_field, form: submission.form, field_identifier: "primary_email", name: "Email")
      submission.form_answers.create!(form_field: first, submitted_answer: "Dana")
      submission.form_answers.create!(form_field: last, submitted_answer: "Doe")
      submission.form_answers.create!(form_field: email, submitted_answer: "dana@example.com")

      expect(submission.decorate.payer_name).to eq("Dana Doe")
      expect(submission.decorate.payer_email).to eq("dana@example.com")
    end

    it "returns a neutral placeholder when there is neither an account nor a typed name" do
      submission = create(:form_submission, person: nil, role: "bulk_payment").decorate

      expect(submission.payer_name).to eq("Anonymous payer")
      expect(submission.payer_email).to be_nil
    end
  end

  describe "#unidentified_anonymous?" do
    it "is true on an anonymous form with no linked person" do
      submission = build(:form_submission, form: build(:form, anonymous: true), person: nil).decorate

      expect(submission.unidentified_anonymous?).to be(true)
    end

    it "is false once the submitter gave a name and email" do
      submission = build(:form_submission, form: build(:form, anonymous: true), person: build(:person)).decorate

      expect(submission.unidentified_anonymous?).to be(false)
    end

    it "is false on a non-anonymous form" do
      submission = build(:form_submission, person: nil).decorate

      expect(submission.unidentified_anonymous?).to be(false)
    end
  end

  describe "#created_by_someone_else?" do
    let(:person) { create(:person) }

    it "is false when no one was signed in" do
      submission = build(:form_submission, person: person, created_by: nil).decorate

      expect(submission.created_by_someone_else?).to be(false)
    end

    it "is false when the submitter filled it in themselves" do
      user = create(:user, person: person)
      submission = build(:form_submission, person: person, created_by: user).decorate

      expect(submission.created_by_someone_else?).to be(false)
    end

    it "is true when a different signed-in person filled it in" do
      submission = build(:form_submission, person: person, created_by: create(:user, person: create(:person))).decorate

      expect(submission.created_by_someone_else?).to be(true)
    end

    it "is false on an anonymous form the submitter didn't identify themselves on" do
      form = create(:form, anonymous: true)
      submission = build(:form_submission, form: form, person: nil, created_by: create(:user, person: create(:person))).decorate

      expect(submission.created_by_someone_else?).to be(false)
    end

    it "is true on an anonymous form when the submitter gave a name and email for someone else" do
      form = create(:form, anonymous: true)
      submission = build(:form_submission, form: form, person: person, created_by: create(:user, person: create(:person))).decorate

      expect(submission.created_by_someone_else?).to be(true)
    end

    it "is true when the signed-in account has no person" do
      submission = build(:form_submission, person: nil, created_by: create(:user, person: nil)).decorate

      expect(submission.created_by_someone_else?).to be(true)
    end
  end

  describe "#link_organization_effects" do
    let(:person) { create(:person, user: nil) }

    def submission_for(form, role: "public", event: nil, position: nil)
      submission = create(:form_submission, form: form, person: person, role: role, event: event)
      if position
        field = create(:form_field, form: form, field_identifier: "organization_position")
        submission.form_answers.create!(form_field: field, submitted_answer: position)
      end
      submission.decorate
    end

    it "names the submission, the on-demand registration, and both affiliation roles" do
      training = create(:event, title: "On-Demand Training", facilitator_training: true, on_demand: true)
      create(:event_registration, event: training, registrant: person)
      submission = submission_for(create(:form, role: "registration"), event: training, position: "Counselor")

      expect(submission.link_organization_effects).to eq([
        "Links it to this submission",
        "Links it to their On-Demand Training registration",
        "Records it in #{person.first_name}'s affiliations as “Counselor” and as a Facilitator once marked Attended"
      ])
    end

    it "drops the wait once the registration is marked attended" do
      training = create(:event, title: "On-Demand Training", facilitator_training: true, on_demand: true)
      create(:event_registration, event: training, registrant: person, status: "attended")
      submission = submission_for(create(:form, role: "registration"), event: training, position: "Counselor")

      expect(submission.link_organization_effects.last)
        .to eq("Records it in #{person.first_name}'s affiliations as “Counselor” and as a Facilitator")
    end

    it "names no Facilitator role for an on-demand agreement with no registration" do
      submission = submission_for(create(:form, role: "registration"), position: "Counselor")

      expect(submission.link_organization_effects.last)
        .to eq("Records it in #{person.first_name}'s affiliations as “Counselor”")
    end

    it "names the Facilitator role a reinstatement confers" do
      submission = submission_for(create(:form, role: "reinstatement"), position: "Counselor")

      expect(submission.link_organization_effects).to eq([
        "Links it to this submission",
        "Records it in #{person.first_name}'s affiliations as “Counselor” and as a Facilitator",
        "Ends any open Facilitator affiliation there, and a job under a different title, the day before it was submitted"
      ])
    end

    it "names only the job title for a form without an agreement role" do
      submission = submission_for(create(:form), position: "Volunteer")

      expect(submission.link_organization_effects).to eq([
        "Links it to this submission",
        "Records it in #{person.first_name}'s affiliations as “Volunteer”"
      ])
    end

    it "still names the affiliation when there's no position or agreement role" do
      submission = submission_for(create(:form))

      expect(submission.link_organization_effects).to eq([
        "Links it to this submission",
        "Records it in #{person.first_name}'s affiliations"
      ])
    end

    it "warns that the submission's org answers replace the saved profile" do
      form = create(:form)
      submission = submission_for(form)
      field = create(:form_field, form: form, field_identifier: "organization_website")
      submission.form_answers.create!(form_field: field, submitted_answer: "harbor.example.org")

      expect(submission.link_organization_effects).to eq([
        "Links it to this submission",
        "Records it in #{person.first_name}'s affiliations",
        "Replaces the organization's saved website, type, work address, and phone with this submission's answers — reapply any newer edits afterward"
      ])
    end
  end
end
