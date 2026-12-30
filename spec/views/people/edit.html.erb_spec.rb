require 'rails_helper'

RSpec.describe "people/edit", type: :view do
  let(:user) { create(:user) }
  let(:admin) { create(:user, :admin) }

  let(:person) { create(:person, pronouns: "sdfsdf") }

  before(:each) do
    assign(:person, person)
    allow(view).to receive(:current_user).and_return(admin)
    allow(view).to receive(:allowed_to?).and_return(true)
    render
  end

  it "displays the edit heading" do
    expect(rendered).to match(/Edit person/)
  end

  it "has a form with the person fields" do
    expect(rendered).to have_field('First/preferred name', with: person.first_name)
    expect(rendered).to have_field('Middle name')
    expect(rendered).to have_field('Last name', with: person.last_name)
    expect(rendered).to have_field('Pronouns', with: person.pronouns)
    expect(rendered).to have_checked_field('person_profile_show_pronouns') if person.profile_show_pronouns
  end

  it "has a link to the show page" do
    expect(rendered).to have_link('Profile', href: person_path(person))
  end

  it "does not offer an account action for the person's login" do
    expect(rendered).not_to have_button("Send sign-in link")
    expect(rendered).not_to have_button("Create account & send sign-in link")
    expect(rendered).not_to have_link("Create user")
  end

  context "when the person has no user" do
    let(:person) { create(:person_without_user, email: "person@example.com") }

    it "does not offer an account action" do
      expect(rendered).to have_content("No user!")
      expect(rendered).not_to have_button("Create account & send sign-in link")
      expect(rendered).not_to have_link("Create user")
    end
  end

  it "has a link to the change password page" do
    expect(rendered).to have_link('Change password', href: change_password_path)
  end

  it "has a link to the home page" do
    expect(rendered).to have_link('Home', href: root_path)
  end

  it "labels both links to the person's full Ahoy activity Activity" do
    expect(rendered).to have_link(
      "Activity",
      exact: true,
      count: 2,
      href: admin_activities_events_path(person_id: person.id, time_period: "all_time", audience: %w[visitors users staff], hide_account: "1", hide_interactions: "1")
    )
  end

  it "shows Topic subscriptions and Memberships cards in associated records" do
    expect(rendered).to have_link("Topic subscriptions")
    expect(rendered).to have_link("Memberships", href: person_memberships_path(person))
  end

  it "shows a CE registrations card linking to the filtered index" do
    expect(rendered).to have_link("CE registrations", href: continuing_education_registrations_path(person_id: person.id))
  end

  context "when person has an associated user" do
    it "displays the user's email as read-only" do
      expect(rendered).to have_content(person.user.email)
      expect(rendered).not_to have_field('person_email')
    end

    it "displays an editable email type field" do
      expect(rendered).to have_select('Primary email type')
    end
  end

  context "when person does not have an associated user" do
    let(:person_without_user) { create(:person, user: nil, pronouns: "they/them", email: "test@example.com") }

    before(:each) do
      assign(:person, person_without_user)
      render
    end

    it "displays an editable email field" do
      expect(rendered).to have_field('Primary email', with: person_without_user.email)
    end

    it "displays an editable email type field" do
      expect(rendered).to have_select('Primary email type')
    end
  end

  it "hides the internal notes field without the admin param" do
    expect(rendered).not_to have_field("Internal notes")
  end

  context "when params[:admin] is present" do
    let(:person) { create(:person, notes: "Met at the spring training") }

    before do
      allow(view).to receive(:params).and_return(ActionController::Parameters.new(admin: "true"))
      render
    end

    it "shows the internal notes field" do
      expect(rendered).to have_field("Internal notes", with: "Met at the spring training")
    end
  end
end
