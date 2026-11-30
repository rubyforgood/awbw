require "rails_helper"

RSpec.describe GrantPeriodDecorator, type: :decorator do
  def period_with(amount_cents:, awarded_cents:)
    period = create(:grant_period, amount_cents:)
    create(:scholarship, grant_period: period, amount_cents: awarded_cents)
    period.decorate
  end

  describe "compact picker amounts" do
    it "abbreviates thousands with one decimal, trimming trailing zeros" do
      period = period_with(amount_cents: 1_000_000, awarded_cents: 250_000)
      expect(period.remaining_compact).to eq("$7.5k")
      expect(period.amount_compact).to eq("$10k")
    end

    it "uses plain dollars under a thousand" do
      period = period_with(amount_cents: 90_000, awarded_cents: 15_000)
      expect(period.remaining_compact).to eq("$750")
      expect(period.amount_compact).to eq("$900")
    end
  end

  describe "#funds_remaining_summary" do
    it "reads as a compact remaining-of-total available summary" do
      period = period_with(amount_cents: 1_000_000, awarded_cents: 250_000)
      expect(period.funds_remaining_summary).to eq("$7.5k of $10k available")
    end
  end
end
