require "rails_helper"

RSpec.describe EventsHelper, type: :helper do
  describe "#attendance_outcome_label" do
    it "words the Attendance filter's choice for beside a count" do
      expect(helper.attendance_outcome_label("attended")).to eq("attended")
      expect(helper.attendance_outcome_label("registered_transferred")).to eq("registered (transferred)")
      expect(helper.attendance_outcome_label(EventRegistration::FILTER_ALL)).to eq("all outcomes")
    end
  end

  describe "#attendance_outcome_title" do
    it "titles the people tile for the Attendance filter's choice" do
      expect(helper.attendance_outcome_title("attended")).to eq("Attended")
      expect(helper.attendance_outcome_title("no_show")).to eq("No shows")
      expect(helper.attendance_outcome_title("incomplete_attendance")).to eq("Partial")
      expect(helper.attendance_outcome_title(EventRegistration::FILTER_ALL)).to eq("People")
    end
  end
end
