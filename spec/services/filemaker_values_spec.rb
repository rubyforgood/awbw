# frozen_string_literal: true

require "rails_helper"

RSpec.describe FilemakerValues do
  describe "RETIRED_DUPLICATE_OF" do
    it "folds only retired organizations, each into one that isn't retired" do
      FilemakerValues::RETIRED_DUPLICATE_OF.each do |retired, original|
        expect(FilemakerValues::RETIRED_RECORDS).to include(retired)
        expect(FilemakerValues::RETIRED_RECORDS).not_to include(original)
      end
    end
  end

  it "renames only organizations it doesn't also leave out" do
    expect(FilemakerValues::RETIRED_RENAMED & FilemakerValues::RETIRED_RECORDS).to be_empty
  end

  describe ".parse_time" do
    let(:pacific) { Time.find_zone(Event::PROGRAM_ZONE) }

    it "reads a month-first date with its time of day in Pacific" do
      expect(described_class.parse_time("11/28/2026 3:15:00 PM")).to eq(pacific.local(2026, 11, 28, 15, 15))
    end

    it "reads a bare date as Pacific midnight" do
      expect(described_class.parse_time("3/4/2026")).to eq(pacific.local(2026, 3, 4))
    end

    it "is nil for a blank or unreadable value" do
      expect(described_class.parse_time("")).to be_nil
      expect(described_class.parse_time("soon")).to be_nil
    end
  end
end
