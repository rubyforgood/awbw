# frozen_string_literal: true

require "rails_helper"

RSpec.describe WorkshopServices::DuplicateFinder do
  describe "#groups" do
    it "skips workshops deleted after the finder read its candidates" do
      a = create(:workshop, title: "Gone soon")
      b = create(:workshop, title: "Gone soon")
      c = create(:workshop, title: "Gone soon")
      create(:workshop, title: "Pair merged")
      e = create(:workshop, title: "Pair merged")
      finder = described_class.new

      a.destroy!
      e.destroy!

      expect(finder.groups.map(&:records)).to eq([ [ b, c ] ])
    end
  end
end
