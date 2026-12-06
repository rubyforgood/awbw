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

  describe "#remaining_chip" do
    it "reads as money left, none left, or overspent" do
      expect(period_with(amount_cents: 1_000, awarded_cents: 400).remaining_chip).to include("$6.00 left", "bg-green-50")
      expect(period_with(amount_cents: 1_000, awarded_cents: 1_000).remaining_chip).to include("None left", "bg-gray-100")

      period = create(:grant_period, amount_cents: 1_000)
      create(:scholarship, grant_period: period, amount_cents: 500)
      period.update_column(:amount_cents, 300)
      expect(period.decorate.remaining_chip).to include("-$2.00 left", "bg-red-50")
    end
  end
end
