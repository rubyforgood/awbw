require "rails_helper"

RSpec.describe EventDay, type: :model do
  let(:event) { create(:event, start_date: Time.zone.local(2026, 7, 23, 9, 0), end_date: Time.zone.local(2026, 7, 24, 16, 0)) }

  describe "#place_on" do
    it "puts the submitted times on the given date" do
      day = described_class.new(event: event, day_number: 2, start_time: "10:30", end_time: "15:00")
      day.place_on(Date.new(2026, 7, 24))

      expect(day.starts_at).to eq(Time.zone.local(2026, 7, 24, 10, 30))
      expect(day.ends_at).to eq(Time.zone.local(2026, 7, 24, 15, 0))
    end

    it "keeps the saved time of day when no new time was submitted" do
      day = create(:event_day, event: event, starts_at: Time.zone.local(2026, 7, 23, 8, 0), ends_at: Time.zone.local(2026, 7, 23, 12, 0))
      day = described_class.find(day.id)
      day.place_on(Date.new(2026, 8, 3))

      expect(day.starts_at).to eq(Time.zone.local(2026, 8, 3, 8, 0))
      expect(day.ends_at).to eq(Time.zone.local(2026, 8, 3, 12, 0))
    end
  end

  describe "validations" do
    it "requires both times" do
      day = build(:event_day, event: event, ends_at: nil)

      expect(day).not_to be_valid
      expect(day.errors[:base]).to include("Day 1 needs a start and end time.")
    end

    it "requires the day to end after it starts" do
      day = build(:event_day, event: event, starts_at: Time.zone.local(2026, 7, 23, 12, 0), ends_at: Time.zone.local(2026, 7, 23, 9, 0))

      expect(day).not_to be_valid
      expect(day.errors[:base]).to include("Day 1 must end after it starts.")
    end
  end
end
