require 'rails_helper'

RSpec.describe "workshop_ideas/edit", type: :view do
  let(:user) { create(:user) }
  let(:admin) { create(:user, :admin) }
  let(:workshop_idea) { create(:workshop_idea, created_by: user, updated_by: user) }

  before(:each) do
    assign(:workshop_idea, workshop_idea)
    allow(view).to receive(:current_user).and_return(user)
    allow(view).to receive(:allowed_to?).and_return(false)

    assign(:windows_types, [])
    assign(:sectors, [])
    assign(:categories_grouped, [])
    assign(:selected_sector_ids, [])
    assign(:selected_category_ids, [])
    assign(:organizations, [])
  end

  it "renders the edit workshop_idea form" do
    render

    assert_select "form[action=?][method=?]", workshop_idea_path(workshop_idea), "post" do
      assert_select "textarea[name=?]", "workshop_idea[title]"

      assert_select "select[name=?]", "workshop_idea[windows_type_id]"

      assert_select "select[name=?]", "workshop_idea[organization_id]"

      assert_select "input[type=hidden][name=?]", "workshop_idea[rhino_tips]"

      assert_select "input[type=hidden][name=?]", "workshop_idea[rhino_objective]"

      assert_select "input[type=hidden][name=?]", "workshop_idea[rhino_materials]"

      assert_select "input[type=hidden][name=?]", "workshop_idea[rhino_introduction]"

      assert_select "input[type=hidden][name=?]", "workshop_idea[rhino_creation]"

      assert_select "input[type=hidden][name=?]", "workshop_idea[rhino_closing]"

      assert_select "input[type=hidden][name=?]", "workshop_idea[rhino_visualization]"

      assert_select "input[type=hidden][name=?]", "workshop_idea[rhino_warm_up]"

      assert_select "input[type=hidden][name=?]", "workshop_idea[rhino_opening_circle]"

      assert_select "input[type=hidden][name=?]", "workshop_idea[rhino_demonstration]"

      assert_select "input[type=hidden][name=?]", "workshop_idea[rhino_setup]"

      assert_select "input[type=hidden][name=?]", "workshop_idea[rhino_optional_materials]"

      assert_select "input[type=hidden][name=?]", "workshop_idea[rhino_notes]"
    end
  end

  context "when viewed by a regular user" do
    before do
      allow(view).to receive(:current_user).and_return(user)
      allow(view).to receive(:allowed_to?).and_return(false)
    end

    it "does not show the staff_notes field" do
      render
      expect(rendered).not_to have_selector("textarea[name='workshop_idea[staff_notes]']")
    end
  end

  context "when viewed by an admin user" do
    before do
      allow(view).to receive(:current_user).and_return(admin)
      allow(view).to receive(:allowed_to?).and_return(true)
    end

    it "shows the staff_notes field" do
      render
      expect(rendered).to have_selector("textarea[name='workshop_idea[staff_notes]']")
    end
  end
end
