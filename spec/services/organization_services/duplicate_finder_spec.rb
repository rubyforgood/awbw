# frozen_string_literal: true

require "rails_helper"

RSpec.describe OrganizationServices::DuplicateFinder do
  describe "#groups" do
    it "skips organizations deleted after the finder read its candidates" do
      a = create(:organization, filemaker_code: "FMGONE")
      b = create(:organization, filemaker_code: "FMGONE")
      c = create(:organization, filemaker_code: "FMGONE")
      create(:organization, filemaker_code: "FMPAIR")
      e = create(:organization, filemaker_code: "FMPAIR")
      finder = described_class.new
      finder.group_count

      a.destroy!
      e.destroy!

      expect(finder.groups.map(&:records)).to contain_exactly(contain_exactly(b, c))
    end

    it "leaves out organizations marked as not duplicates" do
      marked = create_list(:organization, 2, filemaker_code: "FMSAME")
      NotDuplicatePair.mark!(marked)

      finder = described_class.new
      expect(finder.groups).to be_empty
      expect(finder.group_count).to eq(0)
    end
  end
end
