require 'rails_helper'

RSpec.describe "people/show", type: :view do
  let(:admin) { create(:user, :admin) }

  let(:person) { create(:person, profile_show_email: true) }

  before do
    assign(:person, person.decorate)
    allow(view).to receive(:current_user).and_return(admin)
    allow(view).to receive(:allowed_to?).and_return(false)
  end

  describe "attributes" do
    before { render }

    it "renders attributes" do
      expect(rendered).to match(person.first_name)
      expect(rendered).to match(person.last_name)
      expect(rendered).to match(person.user.email)
    end
  end

  describe "user account link" do
    it "links to the person's user account when the viewer can open it" do
      allow(view).to receive(:allowed_to?).with(:show?, person.user).and_return(true)
      render
      expect(rendered).to have_link("User account", href: user_path(person.user))
    end

    it "is hidden when the viewer cannot open the account" do
      render
      expect(rendered).not_to have_link("User account")
    end

    context "when the person has no login" do
      let(:person) { create(:person, user: nil) }

      it "is hidden" do
        allow(view).to receive(:allowed_to?).with(:show?, anything).and_return(true)
        render
        expect(rendered).not_to have_link("User account")
      end
    end
  end
end
