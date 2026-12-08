require "rails_helper"

RSpec.describe CommentsHelper, type: :helper do
  describe "#record_edit_path" do
    it "opens a user account's show page" do
      user = create(:user)

      expect(helper.record_edit_path(user)).to eq(user_path(user))
    end

    it "opens a person's edit page" do
      person = create(:person)

      expect(helper.record_edit_path(person)).to eq(edit_person_path(person))
    end

    it "opens a workshop monthly report's show page" do
      report = create(:workshop_monthly_report)

      expect(helper.record_edit_path(report)).to eq(workshop_monthly_report_path(report))
    end
  end
end
