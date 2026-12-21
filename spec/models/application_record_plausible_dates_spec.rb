require "rails_helper"

RSpec.describe ApplicationRecord do
  describe "date year validation" do
    it "rejects a typo year on any date column instead of crashing the save" do
      feature = create(:feature)

      expect(feature.update(released_on: "20205-06-01")).to be(false)
      expect(feature.errors[:released_on]).to include("must have a year between 1900 and 2100")
    end

    it "rejects a typo year on a datetime column" do
      feature = build(:feature, created_at: Time.zone.local(20205, 6, 1))

      expect(feature).not_to be_valid
      expect(feature.errors[:created_at]).to include("must have a year between 1900 and 2100")
    end

    it "keeps an existing out-of-range date valid when it isn't edited" do
      feature = create(:feature)
      feature.update_column(:released_on, Date.new(1850, 1, 1))

      expect(feature.reload.update(name: "Renamed")).to be(true)
    end
  end
end
