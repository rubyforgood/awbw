require "rails_helper"

RSpec.describe PlausibleDate do
  describe ".cover?" do
    it "accepts dates and times inside the range" do
      expect(described_class.cover?(Date.new(2026, 6, 1))).to be(true)
      expect(described_class.cover?(Time.zone.local(1900, 1, 1))).to be(true)
    end

    it "rejects typo years" do
      expect(described_class.cover?(Date.new(20205, 6, 1))).to be(false)
      expect(described_class.cover?(Date.new(202, 6, 1))).to be(false)
    end
  end

  describe ".parse" do
    it "parses a date param" do
      expect(described_class.parse("2026-06-01")).to eq(Date.new(2026, 6, 1))
    end

    it "is nil for a typo year, junk, or blank" do
      expect(described_class.parse("20205-06-01")).to be_nil
      expect(described_class.parse("not a date")).to be_nil
      expect(described_class.parse("")).to be_nil
      expect(described_class.parse(nil)).to be_nil
    end

    it "is nil for a param too long for Date.parse" do
      expect(described_class.parse("2026-06-01#{" " * 130}")).to be_nil
    end
  end

  describe ".rejected_attributes" do
    it "lists edited date and datetime columns outside the range" do
      feature = create(:feature)
      feature.released_on = "20205-06-01"
      feature.created_at = Time.zone.local(20205, 6, 1)

      expect(described_class.rejected_attributes(feature)).to contain_exactly("released_on", "created_at")
    end

    it "ignores an out-of-range date that wasn't edited" do
      feature = create(:feature)
      feature.update_column(:released_on, Date.new(1850, 1, 1))

      expect(described_class.rejected_attributes(feature.reload)).to be_empty
    end

    it "skips date columns a partial select didn't load" do
      feature = Feature.select(:id, :name).find(create(:feature).id)
      feature.name = "Renamed"

      expect(described_class.rejected_attributes(feature)).to be_empty
    end
  end
end
