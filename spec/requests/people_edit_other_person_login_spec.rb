require "rails_helper"

RSpec.describe "Person edit: an email that signs in to someone else's login", type: :request do
  let(:person) { create(:person, :without_user, email: "shared@example.com", email_2: "second@example.com") }

  before { sign_in create(:user, :admin) }

  def note_for(field)
    Nokogiri::HTML(response.body).at_css("input[name='person[#{field}]']")&.parent&.at_css("[data-other-person-login]")
  end

  it "links the primary email to the other person whose login uses it" do
    owner = create(:person, :without_user, first_name: "Other", last_name: "Owner")
    login = create(:user, person: owner, email: "shared@example.com")

    get edit_person_path(person)

    expect(note_for(:email).text.squish).to eq("Not this person's user account — it's linked to Other Owner")
    expect(note_for(:email).at_css("a[href='#{person_path(owner)}']")).to be_present
    expect(note_for(:email).at_css("a[href='#{user_path(login)}']")).to be_present
    expect(note_for(:email_2)).to be_nil
  end

  it "notes a secondary email whose login is linked to no one" do
    create(:user, email: "second@example.com")

    get edit_person_path(person)

    expect(note_for(:email_2).text.squish).to eq("Not this person's user account — it's linked to no one")
    expect(note_for(:email)).to be_nil
  end
end
