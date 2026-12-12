require "rails_helper"

RSpec.describe "Changing a linked person's email", type: :system do
  let(:admin) { create(:user, :admin) }
  let(:person) { create(:person) }
  let!(:user) { create(:user, email: "login@example.com", person: person) }

  before { sign_in admin }

  it "warns that the login changes, and saves nothing when dismissed" do
    visit edit_person_path(person, admin: true)
    fill_in "Person record email", with: "new@example.com"

    dismiss_confirm(/login email changes too/) { click_button "Save" }

    expect(page).to have_field("Person record email", with: "new@example.com")
    expect(user.reload).to have_attributes(email: "login@example.com", unconfirmed_email: nil)
  end

  it "changes the login email immediately once accepted" do
    visit edit_person_path(person, admin: true)
    fill_in "Person record email", with: "new@example.com"

    accept_confirm { click_button "Save" }

    expect(page).to have_content("Person was successfully updated.")
    expect(user.reload).to have_attributes(email: "new@example.com", unconfirmed_email: nil, confirmed_at: nil)
    expect(person.reload.email).to eq("new@example.com")
  end

  it "saves without asking on the regular edit page" do
    visit edit_person_path(person)
    fill_in "Pronouns", with: "they/them"

    click_button "Save"

    expect(page).to have_content("Person was successfully updated.")
  end
end
