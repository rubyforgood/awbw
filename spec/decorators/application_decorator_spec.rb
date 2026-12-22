require "rails_helper"

RSpec.describe ApplicationDecorator do
  describe "#picker_date" do
    it "formats a date or datetime column for a date input" do
      feature = build_stubbed(:feature, released_on: Date.new(2026, 6, 1), created_at: Time.zone.local(2026, 6, 1, 14, 30))

      expect(feature.decorate.picker_date(:released_on)).to eq("2026-06-01")
      expect(feature.decorate.picker_date(:created_at)).to eq("2026-06-01")
    end

    it "falls back to the saved date when the edited one is out of range" do
      feature = create(:feature, released_on: Date.new(2024, 3, 9))
      feature.released_on = "20245-03-09"

      expect(feature.decorate.picker_date(:released_on)).to eq("2024-03-09")
    end

    it "uses the fallback when the record has no value" do
      feature = build_stubbed(:feature, released_on: nil)

      expect(feature.decorate.picker_date(:released_on, fallback: Date.new(2026, 1, 2))).to eq("2026-01-02")
    end
  end

  describe "#picker_datetime" do
    it "formats a datetime for a datetime-local input" do
      feature = build_stubbed(:feature, created_at: Time.zone.local(2026, 6, 1, 14, 30))

      expect(feature.decorate.picker_datetime(:created_at)).to eq("2026-06-01T14:30")
    end
  end
end
