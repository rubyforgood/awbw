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

  describe "validations that query by date" do
    it "rejects a typo year on a membership without running the overlap query" do
      membership = create(:membership)
      membership.end_date = Date.new(20205, 6, 1)

      expect(membership).not_to be_valid
      expect(membership.errors[:end_date]).to include(PlausibleDate::ERROR_MESSAGE)
    end

    it "rejects a typo year on a membership invoice without running the overlap query" do
      invoice = create(:membership_invoice)
      invoice.end_date = Date.new(20205, 6, 1)

      expect(invoice).not_to be_valid
      expect(invoice.errors[:end_date]).to include(PlausibleDate::ERROR_MESSAGE)
    end
  end

  describe "start/end comparisons" do
    it "reports only the typo, not an end before a typo start" do
      records = {
        create(:membership) => :start_date,
        create(:membership_invoice) => :start_date,
        create(:grant_period) => :starts_on,
        create(:banner, started_at: 1.day.ago, ended_at: 1.day.from_now) => :started_at
      }

      records.each do |record, start_attr|
        record[start_attr] = Date.new(20205, 6, 1)
        record.valid?

        expect(record.errors.attribute_names).to eq([ start_attr ]), "#{record.class}: #{record.errors.full_messages}"
      end
    end
  end
end
