require "rails_helper"

RSpec.describe "Confirming a year in a grant's name", type: :system do
  let(:admin) { create(:user, :admin) }
  let(:grant) { create(:grant, name: "Annual Fund") }

  before { sign_in admin }

  it "holds the first save of a name with a year, then asks to confirm" do
    visit edit_grant_path(grant)
    fill_in "Grant name", with: "Annual Fund 2026/2027"
    click_button "Save"

    expect(page).to have_content("has a year in it")
    expect(grant.reload.name).to eq("Annual Fund")

    dismiss_confirm(/has a year in it/) { click_button "Save" }
    expect(grant.reload.name).to eq("Annual Fund")

    accept_confirm(/has a year in it/) { click_button "Save" }
    expect(page).to have_current_path(grant_path(grant))
    expect(grant.reload.name).to eq("Annual Fund 2026/2027")
  end

  it "saves a name without a year without asking" do
    visit edit_grant_path(grant)
    fill_in "Grant name", with: "Community Fund"

    click_button "Save"

    expect(page).to have_current_path(grant_path(grant))
    expect(grant.reload.name).to eq("Community Fund")
  end
end
