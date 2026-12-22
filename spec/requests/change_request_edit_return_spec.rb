require "rails_helper"

RSpec.describe "Returning to a change request after editing by hand", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:person) { create(:person, last_name: "Rivera") }
  let(:request_record) { create(:profile_change_request, :other, person: person) }
  let(:return_params) { { return_to: "change_request", change_request_id: request_record.id } }
  let(:queue_path) do
    profile_change_requests_path(status: "pending", highlight: request_record.id, edited: 1, anchor: "profile_change_request_#{request_record.id}")
  end

  before { sign_in admin }

  it "links the person edit page back to the card and returns there on save" do
    get edit_person_path(person, return_params)
    expect(response.body).to include("Changes requested", ERB::Util.html_escape(queue_path))

    patch person_path(person), params: { person: { last_name: "Rivers" }, **return_params }
    expect(response).to redirect_to(queue_path)
  end

  it "returns from the organization edit page" do
    organization = create(:organization)

    get edit_organization_path(organization, return_params)
    expect(response.body).to include("Changes requested", ERB::Util.html_escape(queue_path))

    patch organization_path(organization), params: { organization: { name: "Renamed Center" }, **return_params }
    expect(response).to redirect_to(queue_path)
  end

  it "returns from the license edit page" do
    license = create(:professional_license, person: person)

    get edit_professional_license_path(license, return_params)
    expect(response.body).to include("Changes requested", ERB::Util.html_escape(queue_path))

    patch professional_license_path(license, return_params), params: { professional_license: { number: "LIC-2" } }
    expect(response).to redirect_to(queue_path)
  end

  it "returns from the login edit page through the email confirm step" do
    user = create(:user, person: person, email: "old@example.com")

    get edit_user_path(user, return_params)
    expect(response.body).to include("Changes requested", ERB::Util.html_escape(queue_path))

    patch user_path(user), params: { user: { email: "new@example.com" }, **return_params }
    expect(response).to redirect_to(confirm_email_change_user_path(user, return_params))

    get confirm_email_change_user_path(user, return_params)
    expect(response.body).to include('name="change_request_id"')

    post process_email_change_user_path(user), params: { send_confirmation: "0", **return_params }
    expect(response).to redirect_to(queue_path)
  end

  it "returns from a login save that needs no confirm step" do
    user = create(:user, person: person)

    patch user_path(user), params: { user: { notes: "Checked" }, **return_params }
    expect(response).to redirect_to(queue_path)
  end

  it "makes Mark as done the main button on the card it returns to" do
    email_request = create(:profile_change_request, :secondary_email, person: create(:person))
    card_buttons = ->(path) {
      get path
      card = Nokogiri::HTML(response.body).at_css("#profile_change_request_#{email_request.id}")
      card.css("button, input[type=submit]").to_h { |button| [ (button["value"] || button.text).strip, button["class"].split.include?("bg-primary") ] }
    }

    expect(card_buttons.call(profile_change_requests_path(highlight: email_request.id))).to include("Apply now" => true, "Mark as done" => false)
    expect(card_buttons.call(profile_change_requests_path(highlight: email_request.id, edited: 1))).to include("Apply now" => false, "Mark as done" => true)
  end
end
