require "rails_helper"

RSpec.describe WorkshopMonthlyReportDecorator do
  describe "#other_sector_text" do
    it "returns the described other sector" do
      report = build(:workshop_monthly_report, other_sector_description: " Foster youth ").decorate
      expect(report.other_sector_text).to eq("Foster youth")
    end

    it "is nil for placeholder answers" do
      %w[na N/A none 0].each do |placeholder|
        report = build(:workshop_monthly_report, other_sector_description: placeholder).decorate
        expect(report.other_sector_text).to be_nil
      end
    end

    it "is nil when blank" do
      expect(build(:workshop_monthly_report).decorate.other_sector_text).to be_nil
    end
  end
end
