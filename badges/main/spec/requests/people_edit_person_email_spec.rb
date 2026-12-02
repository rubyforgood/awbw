require "rails_helper"

RSpec.describe "Person edit: the person record's primary email", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:person) { create(:person) }
  let(:user) { create(:user, email: "login@example.com", person: person) }

  before do
    user
    sign_in admin
  end

  def record_email_note
    Nokogiri::HTML(response.body).at_css("[data-record-email]")
  end

  def record_email_input
    Nokogiri::HTML(response.body).at_css("input[name='person[email]']")
  end

  context "when the record email differs from the login email" do
    before { person.update_columns(email: "stale@example.com") }

    it "flags the record email without the param" do
      get edit_person_path(person)

      expect(record_email_note.text).to include("stale@example.com", "Person record differs:")
    end

    it "flags the record email with admin=true" do
      get edit_person_path(person, admin: true)

      expect(record_email_note.text).to include("stale@example.com", "Person record differs:")
    end
  end

  context "when the record email matches the login email" do
    it "hides the record email without the param" do
      get edit_person_path(person)

      expect(record_email_note).to be_nil
      expect(record_email_input).to be_nil
    end
  end

  context "with admin=true" do
    it "offers the record email as an editable field" do
      person.update_columns(email: "stale@example.com")

      get edit_person_path(person, admin: true)

      expect(record_email_input["value"]).to eq("stale@example.com")
    end

    it "saves an edited record email without touching the login" do
      patch person_path(person), params: { person: { email: "fixed@example.com" } }

      expect(person.reload.email).to eq("fixed@example.com")
      expect(user.reload.email).to eq("login@example.com")
    end
  end
end
