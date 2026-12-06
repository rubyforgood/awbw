require "rails_helper"

RSpec.describe AffiliationServices::Reinstate do
  let(:person) { create(:person) }
  let(:organization) { create(:organization) }
  let(:reinstated_on) { Date.new(2026, 8, 14) }

  def reinstate(job_title: nil, untitled_job: true, **options)
    described_class.call(person: person, organization: organization, job_title: job_title,
                         reinstated_on: reinstated_on, untitled_job: untitled_job, **options)
  end

  def rows
    person.affiliations.where(organization: organization).order(:id).map { |a| [ a.type, a.title, a.start_date, a.end_date ] }
  end

  describe "the Facilitator affiliation" do
    it "ends an open one at the organization the day before and starts a new one" do
      open = create(:affiliation, person: person, organization: organization, type: "facilitator", start_date: Date.new(2022, 3, 1))

      reinstate

      expect(open.reload.end_date).to eq(Date.new(2026, 8, 13))
      expect(person.affiliations.facilitators.where(organization: organization).pluck(:start_date, :end_date))
        .to contain_exactly([ Date.new(2022, 3, 1), Date.new(2026, 8, 13) ], [ reinstated_on, nil ])
    end

    it "leaves an already-ended one as it is and starts a new one" do
      ended = create(:affiliation, person: person, organization: organization, type: "facilitator",
                                   start_date: Date.new(2022, 3, 1), end_date: Date.new(2024, 6, 30))

      reinstate

      expect(ended.reload.end_date).to eq(Date.new(2024, 6, 30))
      expect(person.affiliations.facilitators.where(organization: organization, end_date: nil).pluck(:start_date))
        .to eq([ reinstated_on ])
    end

    it "notes on each row why it ended or started" do
      open = create(:affiliation, person: person, organization: organization, type: "facilitator", start_date: Date.new(2022, 3, 1))

      reinstate

      started = person.affiliations.facilitators.find_by(organization: organization, start_date: reinstated_on)
      expect(open.comments.pluck(:topic)).to eq([ described_class::COMMENT_TOPIC ])
      expect(started.comments.pluck(:topic)).to eq([ described_class::COMMENT_TOPIC ])
    end

    it "changes nothing when run again for the same reinstatement" do
      create(:affiliation, person: person, organization: organization, type: "facilitator", start_date: Date.new(2022, 3, 1))
      reinstate(job_title: "Counselor")

      expect { reinstate(job_title: "Counselor") }.not_to change { rows }
    end

    it "leaves Facilitator affiliations at other organizations alone" do
      elsewhere = create(:affiliation, person: person, type: "facilitator", start_date: Date.new(2022, 3, 1))

      reinstate

      expect(elsewhere.reload.end_date).to be_nil
    end
  end

  describe "the job affiliation" do
    it "keeps the job they hold when the title is unchanged" do
      job = create(:affiliation, person: person, organization: organization, type: "job", title: "Counselor")

      reinstate(job_title: "counselor")

      expect(person.affiliations.jobs.where(organization: organization)).to contain_exactly(job)
      expect(job.reload.end_date).to be_nil
    end

    it "ends the job they held the day before and starts the new one when the title changed" do
      job = create(:affiliation, person: person, organization: organization, type: "job", title: "Counselor")

      reinstate(job_title: "Program director")

      expect(job.reload.end_date).to eq(Date.new(2026, 8, 13))
      expect(person.affiliations.jobs.where(organization: organization, end_date: nil).pluck(:title))
        .to eq([ "Program director" ])
    end

    it "titles an untitled job they hold" do
      job = create(:affiliation, person: person, organization: organization, type: "job", title: nil)

      reinstate(job_title: "Program director")

      expect(person.affiliations.jobs.where(organization: organization)).to contain_exactly(job)
      expect(job.reload.title).to eq("Program director")
    end

    it "keeps the job they hold when the form gives no job title" do
      job = create(:affiliation, person: person, organization: organization, type: "job", title: "Counselor")

      reinstate

      expect(person.affiliations.jobs.where(organization: organization)).to contain_exactly(job)
      expect(job.reload.end_date).to be_nil
    end

    it "starts an untitled job when the form gives no job title and they hold none" do
      reinstate

      expect(person.affiliations.jobs.where(organization: organization).pluck(:title)).to eq([ nil ])
    end

    it "starts no untitled job when no form describes the org" do
      reinstate(untitled_job: false)

      expect(person.affiliations.jobs.where(organization: organization)).to be_empty
    end

    it "treats a job title of exactly Facilitator as none" do
      reinstate(job_title: "Facilitator")

      expect(person.affiliations.jobs.where(organization: organization).pluck(:title)).to eq([ nil ])
    end
  end

  it "points the new rows at the submitted work address" do
    address = create(:address, addressable: organization)

    reinstate(job_title: "Counselor", organization_address: address)

    expect(person.affiliations.where(organization: organization, end_date: nil).pluck(:organization_address_id).uniq)
      .to eq([ address.id ])
  end
end
