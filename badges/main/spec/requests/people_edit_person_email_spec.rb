require "rails_helper"

RSpec.describe "Person edit: the person record's primary email", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:person) { create(:person) }
  let(:user) { create(:user, email: "login@example.com", person: person) }

  before do
    user
    sign_in admin
  end

  def primary_email
    Nokogiri::HTML(response.body).at_css("[data-primary-email]")
  end

  def login_email_note
    Nokogiri::HTML(response.body).at_css("[data-login-email]")
  end

  def record_email_input
    Nokogiri::HTML(response.body).at_css("input[name='person[email]']")
  end

  context "when the record email differs from the login email" do
    before { person.update_columns(email: "stale@example.com") }

    it "shows the record email as the primary email and flags the login email" do
      get edit_person_path(person)

      expect(primary_email.text).to eq("stale@example.com")
      expect(login_email_note.text).to include("login@example.com", "Login email differs:")
    end

    it "flags the login email with admin=true" do
      get edit_person_path(person, admin: true)

      expect(login_email_note.text).to include("login@example.com", "Login email differs:")
    end
  end

  it "saves without a prompt when the email field isn't shown" do
    get edit_person_path(person)

    expect(Nokogiri::HTML(response.body).at_css("[type='submit'][data-turbo-confirm]")).to be_nil
  end

  context "when the record email matches the login email" do
    it "shows the primary email with no mismatch flag" do
      get edit_person_path(person)

      expect(primary_email.text).to eq("login@example.com")
      expect(login_email_note).to be_nil
      expect(record_email_input).to be_nil
    end
  end

  context "with admin=true" do
    it "offers the record email as an editable field" do
      person.update_columns(email: "stale@example.com")

      get edit_person_path(person, admin: true)

      expect(record_email_input["value"]).to eq("stale@example.com")
    end

    it "warns before a changed email changes the login" do
      get edit_person_path(person, admin: true)

      save = Nokogiri::HTML(response.body).at_css("[type='submit'][data-turbo-confirm]")
      expect(save["data-turbo-confirm"]).to include("login email")
    end

    it "sends a new email to the login, pending confirmation" do
      patch person_path(person), params: { person: { email: "new@example.com" } }

      expect(response).to redirect_to(confirm_email_change_user_path(user))
      expect(user.reload).to have_attributes(email: "login@example.com", unconfirmed_email: "new@example.com")
      expect(person.reload.email).to eq("login@example.com")
    end

    it "keeps the person unchanged when the login can't take the email" do
      create(:user, email: "taken@example.com")

      patch person_path(person), params: { person: { email: "taken@example.com", pronouns: "they/them" } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("couldn&#39;t change the login email")
      expect(person.reload).to have_attributes(email: "login@example.com", pronouns: nil)
      expect(user.reload.unconfirmed_email).to be_nil
    end

    it "fixes a drifted record email to the login without touching the login" do
      person.update_columns(email: "stale@example.com")

      patch person_path(person), params: { person: { email: "login@example.com" } }

      expect(person.reload.email).to eq("login@example.com")
      expect(user.reload.unconfirmed_email).to be_nil
    end

    it "leaves the login alone when the record email isn't edited" do
      person.update_columns(email: "stale@example.com")

      patch person_path(person), params: { person: { email: "stale@example.com", pronouns: "they/them" } }

      expect(person.reload).to have_attributes(email: "stale@example.com", pronouns: "they/them")
      expect(user.reload.unconfirmed_email).to be_nil
    end
  end
end
