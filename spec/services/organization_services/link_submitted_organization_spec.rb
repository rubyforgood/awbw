require "rails_helper"

RSpec.describe OrganizationServices::LinkSubmittedOrganization do
  let(:person) { create(:person, user: nil) }
  let(:organization) { create(:organization, name: "Harbor Family Shelter") }
  let(:entry) do
    {
      org_name: "Harbor Family Shelter",
      position: "Counselor",
      website: "https://harbor.example.org",
      organization_type: nil,
      address: {}
    }
  end

  describe ".call" do
    it "on a reinstatement, creates the job and Facilitator affiliations, dating the facilitator one" do
      described_class.call(person: person, organization: organization, entry: entry,
                           scenario: "reinstatement", training_date: Date.new(2026, 8, 14))

      titles = person.affiliations.where(organization: organization).map { |a| [ a.display_title, a.start_date ] }
      expect(titles).to contain_exactly([ "Counselor", nil ], [ "Facilitator", Date.new(2026, 8, 14) ])
    end

    it "skips the Facilitator affiliation for scenarios that don't confer it" do
      described_class.call(person: person, organization: organization, entry: entry,
                           scenario: "non_facilitator_training")
      described_class.call(person: person, organization: organization, entry: entry,
                           scenario: nil)

      expect(person.affiliations.where(organization: organization).map(&:display_title)).to eq([ "Counselor" ])
    end

    it "records the submission answer behind an org-type 'Other'" do
      field = create(:form_field, field_identifier: "organization_type")
      submission = create(:form_submission, form: field.form, person: person)
      answer = create(:form_answer, form_submission: submission, form_field: field, submitted_answer: "Other: Mobile clinic")

      described_class.call(person: person, organization: organization, scenario: nil,
                           entry: entry.merge(organization_type: "Other: Mobile clinic", submission: submission))

      expect(organization.other_responses.sole.source_form_answer).to eq(answer)
    end

    it "fills blank profile fields and reports them as saved" do
      result = described_class.call(person: person, organization: organization, entry: entry,
                                    scenario: "on_demand")

      expect(organization.reload.website_url).to eq("https://harbor.example.org")
      expect(result.saved.map(&:field)).to include("website_url")
      expect(result.notice(organization: organization, verb: "linked"))
        .to include("Harbor Family Shelter linked.", "Saved from the form")
    end

    it "adds the submitted organization phone as the org's primary and reports it" do
      result = described_class.call(person: person, organization: organization,
                                    entry: entry.merge(phone: "555-400-1000"), scenario: "on_demand")

      expect(organization.contact_methods.sole).to have_attributes(value: "555-400-1000", primary: true)
      expect(result.saved.map(&:field)).to include("phone")
    end

    it "replaces a saved value and warns the admin to reapply any newer edit" do
      organization.update!(organization_type: "School")
      differing = entry.merge(organization_type: "Government Agency")

      result = described_class.call(person: person, organization: organization, entry: differing,
                                    scenario: "on_demand")

      expect(organization.reload.organization_type).to eq("Government Agency")
      expect(result.warning(organization: organization)).to include("replaced saved values", "was “School”", "reapply")
    end

    it "returns no warning when nothing conflicts" do
      result = described_class.call(person: person, organization: organization, entry: entry,
                                    scenario: "on_demand")

      expect(result.warning(organization: organization)).to be_nil
    end

    it "confers no Facilitator affiliation for a training scenario without a registration" do
      %w[on_demand facilitator_training].each do |scenario|
        described_class.call(person: person, organization: organization, entry: entry, scenario: scenario,
                             training_date: Date.new(2026, 8, 14))
      end

      expect(person.affiliations.facilitators.where(organization: organization)).to be_empty
    end

    it "creates an untitled job affiliation when the form gives no position" do
      described_class.call(person: person, organization: organization, entry: entry.merge(position: nil),
                           scenario: "non_facilitator_training")

      expect(person.affiliations.jobs.where(organization: organization).pluck(:title)).to eq([ nil ])
    end

    it "still confers a reinstatement's Facilitator affiliation when no entry describes the org" do
      described_class.call(person: person, organization: organization, entry: nil,
                           scenario: "reinstatement", training_date: Date.new(2026, 8, 14))

      expect(person.affiliations.where(organization: organization).map(&:display_title)).to eq([ "Facilitator" ])
    end

    it "on a reinstatement, creates a fresh Facilitator affiliation dated to the submission when the old one ended" do
      ended = create(:affiliation, person: person, organization: organization, type: "facilitator",
                     start_date: Date.new(2022, 3, 1), end_date: Date.new(2024, 6, 30))

      described_class.call(person: person, organization: organization, entry: entry,
                           training_date: Date.new(2026, 8, 14),
                           scenario: "reinstatement")

      expect(ended.reload.end_date).to eq(Date.new(2024, 6, 30))
      facilitators = person.affiliations.facilitators.where(organization: organization).order(:start_date)
      expect(facilitators.map(&:start_date)).to eq([ Date.new(2022, 3, 1), Date.new(2026, 8, 14) ])
      expect(facilitators.last).to be_active
    end

    it "on a reinstatement, ends an open Facilitator affiliation the day before and starts a new one" do
      open = create(:affiliation, person: person, organization: organization, type: "facilitator",
                    start_date: Date.new(2022, 3, 1))

      described_class.call(person: person, organization: organization, entry: entry,
                           training_date: Date.new(2026, 8, 14),
                           scenario: "reinstatement")

      expect(open.reload.end_date).to eq(Date.new(2026, 8, 13))
      expect(person.affiliations.facilitators.where(organization: organization, end_date: nil).pluck(:start_date))
        .to eq([ Date.new(2026, 8, 14) ])
    end

    it "anchors the affiliation to the org's sole address when none was submitted" do
      address = create(:address, addressable: organization)

      described_class.call(person: person, organization: organization, entry: entry,
                           scenario: "on_demand")

      expect(person.affiliations.where(organization: organization).pluck(:organization_address_id).uniq)
        .to eq([ address.id ])
    end

    context "when the submitted address has no country" do
      let(:address_answers) { { street_address: "1 Main St", city: "Fresno", state: "CA", zip_code: "93701", country: "" } }

      it "creates the org address in the United States" do
        result = described_class.call(person: person, organization: organization,
                                      entry: entry.merge(address: address_answers), scenario: "on_demand")

        expect(result.address.country).to eq(Address::DEFAULT_COUNTRY)
      end

      it "fills a blank country on the org's matching address" do
        existing = create(:address, addressable: organization, street_address: "1 Main St", city: "Fresno",
                                    state: "CA", zip_code: "93701", country: nil)

        described_class.call(person: person, organization: organization,
                             entry: entry.merge(address: address_answers), scenario: "on_demand")

        expect(existing.reload.country).to eq(Address::DEFAULT_COUNTRY)
      end

      it "keeps a country already on the org's matching address" do
        existing = create(:address, addressable: organization, street_address: "1 Main St", city: "Fresno",
                                    state: "CA", zip_code: "93701", country: "Mexico")

        described_class.call(person: person, organization: organization,
                             entry: entry.merge(address: address_answers), scenario: "on_demand")

        expect(existing.reload.country).to eq("Mexico")
      end
    end

    it "leaves the country blank for a state no US state answers to, placing it Outside USA" do
      address_answers = { street_address: "1 King St", city: "Toronto", state: "ON", zip_code: "M5H", country: "" }

      result = described_class.call(person: person, organization: organization,
                                    entry: entry.merge(address: address_answers), scenario: "on_demand")

      expect(result.address).to have_attributes(country: nil, locality: Address::OUTSIDE_USA)
    end

    it "keeps a submitted country" do
      address_answers = { street_address: "1 King St", city: "Toronto", state: "ON", zip_code: "M5H", country: "Canada" }

      result = described_class.call(person: person, organization: organization,
                                    entry: entry.merge(address: address_answers), scenario: "on_demand")

      expect(result.address.country).to eq("Canada")
    end
  end
end
