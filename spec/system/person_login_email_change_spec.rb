require "rails_helper"

RSpec.describe "Changing a linked person's email", type: :system do
  let(:admin) { create(:user, :admin) }
  let(:person) { create(:person) }
  let!(:user) { create(:user, email: "login@example.com", person: person) }

  before { sign_in admin }

  it "warns that the login changes, and saves nothing when dismissed" do
    visit edit_person_path(person, admin: true)
    fill_in "Person record email", with: "new@example.com"

    dismiss_confirm(/changes their login email/) { click_button "Save" }

    expect(page).to have_field("Person record email", with: "new@example.com")
    expect(user.reload.unconfirmed_email).to be_nil
  end

  it "sends the change to the login once accepted" do
    visit edit_person_path(person, admin: true)
    fill_in "Person record email", with: "new@example.com"

    accept_confirm { click_button "Save" }

    expect(page).to have_content("Email change saved")
    expect(user.reload.unconfirmed_email).to eq("new@example.com")
  end

  it "saves without asking when the email is untouched" do
    visit edit_person_path(person, admin: true)
    fill_in "Pronouns", with: "they/them"

    click_button "Save"

    expect(page).to have_content("Person was successfully updated.")
  end
end
