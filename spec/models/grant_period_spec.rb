require "rails_helper"

RSpec.describe GrantPeriod, type: :model do
  let(:grant) { create(:grant, periods_count: 0, eligibility_criteria: "Be a facilitator", tasks: "Send a report") }

  describe "associations" do
    it { is_expected.to belong_to(:grant) }
    it { is_expected.to have_many(:scholarships).dependent(:restrict_with_error) }
  end

  describe "validations" do
    it { is_expected.to validate_numericality_of(:amount_cents).is_greater_than_or_equal_to(0) }

    it "rejects a second period in the same year" do
      create(:grant_period, grant:, funds_received_on: Date.new(2026, 1, 5))
      duplicate = build(:grant_period, grant:, funds_received_on: Date.new(2026, 9, 1))
      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:base]).to include("This grant already has a 2026 period")
    end

    it "rejects an end before the start" do
      period = build(:grant_period, grant:, starts_on: Date.new(2026, 7, 1), ends_on: Date.new(2026, 6, 1))
      expect(period).not_to be_valid
      expect(period.errors[:ends_on]).to include("must be on or after the start date")
    end

    it "won't drop below the scholarships already awarded from it" do
      period = create(:grant_period, grant:, amount_cents: 100_000)
      create(:scholarship, grant_period: period, amount_cents: 60_000)

      period.amount_cents = 50_000
      expect(period).not_to be_valid
      expect(period.errors[:amount_cents]).to include("can't be less than the $600 already awarded in scholarships")

      period.amount_cents = 60_000
      expect(period).to be_valid
    end
  end

  describe "terms" do
    it "copies the grant's terms when none are given" do
      period = create(:grant_period, grant:)
      expect(period.eligibility_criteria_list).to eq([ "Be a facilitator" ])
      expect(period.task_list).to eq([ "Send a report" ])
    end

    it "keeps its own terms, and later grant edits leave it alone" do
      period = create(:grant_period, grant:, tasks: "Present at the showcase")
      grant.update!(tasks: "Something new")
      expect(period.reload.task_list).to eq([ "Present at the showcase" ])
    end
  end

  describe "#label" do
    it "is the calendar year, from the start date first" do
      expect(build(:grant_period, starts_on: Date.new(2026, 1, 1), funds_received_on: Date.new(2025, 12, 1)).label).to eq("2026")
      expect(build(:grant_period, funds_received_on: nil, funds_allocation_deadline: Date.new(2027, 3, 1)).label).to eq("2027")
    end

    it "shows a span for a period running into a later year" do
      expect(build(:grant_period, starts_on: Date.new(2025, 7, 1), ends_on: Date.new(2026, 6, 30)).label).to eq("2025–26")
      expect(build(:grant_period, starts_on: Date.new(2014, 1, 1), ends_on: Date.new(2017, 12, 31)).label).to eq("2014–2017")
    end

    it "is nil without dates" do
      expect(build(:grant_period, funds_received_on: nil, funds_allocation_deadline: nil).label).to be_nil
    end
  end

  describe "#name_with_funder" do
    it "names the grant, the period and the funder" do
      grant.update!(name: "Annual Fund", funder: create(:organization, name: "Acme Foundation"))
      period = build(:grant_period, grant:, funds_received_on: Date.new(2026, 1, 5))
      expect(period.name_with_funder).to eq("Annual Fund · 2026 (Acme Foundation)")
    end
  end

  describe "#following" do
    it "starts the next period a year on with the grant's current terms and no money yet" do
      period = create(:grant_period, grant:, amount_cents: 90_000, starts_on: Date.new(2025, 7, 1), ends_on: Date.new(2026, 6, 30),
                                     funds_allocation_deadline: Date.new(2026, 5, 1), tasks: "Old task")
      following = period.following

      expect(following).to be_new_record
      expect(following).to have_attributes(grant:, starts_on: Date.new(2026, 7, 1), ends_on: Date.new(2027, 6, 30),
                                           funds_allocation_deadline: Date.new(2027, 5, 1), funds_received_on: nil,
                                           amount_cents: 0, tasks: "Send a report")
      expect(grant.grant_periods.reload.size).to eq(1)
    end
  end

  describe "money" do
    let(:period) { create(:grant_period, grant:, amount_cents: 100_000) }

    it "converts dollars to cents and back" do
      period.amount_dollars = "1234.56"
      expect(period.amount_cents).to eq(123_456)
      expect(period.amount_dollars).to eq(1234.56)
    end

    it "leaves declined scholarships out of the remaining funds" do
      create(:scholarship, grant_period: period, amount_cents: 30_000)
      create(:scholarship, grant_period: period, amount_cents: 20_000).decline_agreement!("Not this year")
      expect(period.remaining_cents).to eq(70_000)
    end
  end

  describe ".selectable_for" do
    it "lists periods with funds left, plus the one a scholarship already draws from" do
      open_period = create(:grant_period, grant:, amount_cents: 100_000, funds_received_on: Date.new(2026, 1, 1))
      spent = create(:grant_period, grant:, amount_cents: 30_000, funds_received_on: Date.new(2025, 1, 1))
      scholarship = create(:scholarship, grant_period: spent, amount_cents: 30_000)

      expect(GrantPeriod.selectable_for(Scholarship.new)).to contain_exactly(open_period)
      expect(GrantPeriod.selectable_for(scholarship)).to contain_exactly(open_period, spent)
    end
  end
end
