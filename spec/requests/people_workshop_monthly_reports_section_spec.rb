require "rails_helper"

RSpec.describe "Person profile workshop monthly reports section", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:owner_user) { create(:user, :invited, :with_person) }
  let(:person) { owner_user.person }
  let(:outsider) { create(:user, :invited) }

  def get_workshop_monthly_reports_section
    get person_path(person, section: "workshop_monthly_reports"),
        headers: { "Turbo-Frame" => "person_workshop_monthly_reports_section" }
  end

  it "excludes an unauthored report the person's user created" do
    sign_in owner_user
    report = create(:workshop_monthly_report, created_by: owner_user, author: nil)

    get_workshop_monthly_reports_section

    expect(response).to be_successful
    expect(response.body).not_to include(workshop_monthly_report_path(report))
  end

  it "lists a report the person explicitly authored" do
    sign_in admin
    report = create(:workshop_monthly_report, created_by: create(:user), author: person)

    get_workshop_monthly_reports_section

    expect(response.body).to include(workshop_monthly_report_path(report))
  end

  it "excludes a report created by their user but authored by someone else" do
    sign_in owner_user
    report = create(:workshop_monthly_report, created_by: owner_user, author: create(:person))

    get_workshop_monthly_reports_section

    expect(response.body).not_to include(workshop_monthly_report_path(report))
  end

  it "denies the section to a non-owner" do
    sign_in outsider
    create(:workshop_monthly_report, created_by: owner_user)

    get_workshop_monthly_reports_section

    expect(response).to redirect_to(root_path)
  end

  describe "section visibility on the full profile (deprecated functionality)" do
    it "shows the section heading when the person has workshop monthly reports" do
      sign_in owner_user
      create(:workshop_monthly_report, created_by: owner_user, author: person)

      get person_path(person)

      expect(response.body).to include("Workshop monthly reports submitted")
    end

    it "hides the section heading when the person has none" do
      sign_in owner_user

      get person_path(person)

      expect(response.body).not_to include("Workshop monthly reports submitted")
    end
  end
end
