require "rails_helper"

RSpec.describe DateInputHelper, type: :helper do
  describe "#date_input_bounds" do
    it "caps a date input at four-digit years" do
      expect(helper.date_input_bounds).to eq(min: "1900-01-01", max: "2100-12-31")
    end

    it "caps a datetime-local input at four-digit years" do
      expect(helper.date_input_bounds(:datetime)).to eq(min: "1900-01-01T00:00", max: "2100-12-31T23:59")
    end
  end

  describe "#date_input_attrs" do
    it "formats the record's date with the bounds" do
      feature = build_stubbed(:feature, released_on: Date.new(2026, 6, 1))

      expect(helper.date_input_attrs(feature, :released_on)).to eq(value: "2026-06-01", min: "1900-01-01", max: "2100-12-31")
    end

    it "falls back to the saved date when the edited one is out of range" do
      feature = create(:feature, released_on: Date.new(2024, 3, 9))
      feature.released_on = "20245-03-09"

      expect(helper.date_input_attrs(feature, :released_on)[:value]).to eq("2024-03-09")
    end

    it "formats a datetime for a datetime-local input" do
      feature = build_stubbed(:feature, created_at: Time.zone.local(2026, 6, 1, 14, 30))

      expect(helper.date_input_attrs(feature, :created_at, type: :datetime)[:value]).to eq("2026-06-01T14:30")
    end

    it "uses the fallback when the record has no value" do
      feature = build_stubbed(:feature, released_on: nil)

      expect(helper.date_input_attrs(feature, :released_on, fallback: Date.new(2026, 1, 2))[:value]).to eq("2026-01-02")
    end
  end
end
