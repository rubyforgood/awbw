require "rails_helper"

RSpec.describe "Staff aliases", type: :request do
  let(:admin) { create(:user, :admin) }

  it "is not allowed for non-admins" do
    sign_in create(:user)
    get staff_aliases_path
    expect(response).to redirect_to(root_path)
  end

  context "as an admin" do
    before { sign_in admin }

    it "lists each alias with the user and person it names, and ignored ones" do
      named = create(:staff_alias, name: "Pat S", user: create(:user, person: create(:person)))
      ignored = create(:staff_alias, :ignored, name: "Volunteer")

      get staff_aliases_path

      expect(response).to be_successful
      row = Capybara.string(response.body).find("##{ActionView::RecordIdentifier.dom_id(named)}")
      expect(row).to have_link(named.user.email, href: user_path(named.user))
      expect(row).to have_link(named.user.person.full_name, href: person_path(named.user.person))
      expect(Capybara.string(response.body).find("##{ActionView::RecordIdentifier.dom_id(ignored)}")).to have_text("Ignored")
    end

    it "links back to Affiliations (AWBW-only) when the app organization is known" do
      app_org = create(:organization, name: Setting.organization_name)

      get staff_aliases_path

      expect(Capybara.string(response.body)).to have_link("Affiliations (AWBW-only)", href: affiliations_path(organization_id: app_org.id, status: "Active"))
    end
  end
end
