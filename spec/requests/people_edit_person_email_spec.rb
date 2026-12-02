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

  context "when the record email matches the login email" do
    it "shows the primary email read-only with no mismatch flag" do
      get edit_person_path(person)

      expect(primary_email.text).to eq("login@example.com")
      expect(login_email_note).to be_nil
      expect(record_email_input).to be_nil
    end
  end

  context "with admin=true" do
    it "offers the record email as an editable field in place of the read-only one" do
      person.update_columns(email: "stale@example.com")

      get edit_person_path(person, admin: true)

      expect(record_email_input["value"]).to eq("stale@example.com")
      expect(primary_email).to be_nil
    end

    it "saves an edited record email without touching the login" do
      patch person_path(person), params: { person: { email: "fixed@example.com" } }

      expect(person.reload.email).to eq("fixed@example.com")
      expect(user.reload.email).to eq("login@example.com")
    end
  end
end
