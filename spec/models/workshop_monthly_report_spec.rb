require 'rails_helper'

RSpec.describe WorkshopMonthlyReport do
  it_behaves_like "author_creditable", factory: :workshop_monthly_report, org_credited: false,
                                      anonymous_when_unattributed: true

  describe "#author_credit" do
    it "reads Anonymous for an unauthored report, even when the creator has a person" do
      report = create(:workshop_monthly_report, author: nil, created_by: create(:user, :with_person))
      expect(report.author_credit).to eq("Anonymous")
    end

    it "reads Anonymous when there is no author and no creator person" do
      report = create(:workshop_monthly_report, author: nil, created_by: create(:user, person: nil))
      expect(report.author_credit).to eq("Anonymous")
    end

    it "reads Anonymous when the creator's person opted out of being credited" do
      creator = create(:user, person: create(:person, :anonymous_contributions))
      report = create(:workshop_monthly_report, author: nil, created_by: creator)
      expect(report.author_credit).to eq("Anonymous")
    end
  end

  describe ".search" do
    it "filters by author_name matching the credited author" do
      author = create(:person, first_name: "Bartholomew", last_name: "Snazzlepants")
      report = create(:workshop_monthly_report, author: author)
      other = create(:workshop_monthly_report)

      results = WorkshopMonthlyReport.search(author_name: "Bartholomew")

      expect(results).to include(report)
      expect(results).not_to include(other)
    end

    it "does not match the submitter by author_name when no author is named" do
      submitter = create(:person, first_name: "Bartholomew", last_name: "Snazzlepants")
      report = create(:workshop_monthly_report, author: nil, created_by: create(:user, person: submitter))
      other = create(:workshop_monthly_report)

      results = WorkshopMonthlyReport.search(author_name: "Bartholomew")

      expect(results).not_to include(report, other)
    end
  end
end
