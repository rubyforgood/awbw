require "rails_helper"

RSpec.describe "Date filters with a typo year", type: :request do
  let(:typo) { "20205-06-01" }

  before { sign_in create(:user, :admin) }

  it "lists features without crashing" do
    get features_path(released_from: typo, released_to: typo), headers: { "Turbo-Frame" => "features_results" }

    expect(response).to have_http_status(:ok)
  end

  it "lists activity events without crashing" do
    get admin_activities_events_path(from: typo, to: typo)

    expect(response).to have_http_status(:ok)
  end

  it "re-renders the event copy form for a typo start date" do
    event = create(:event)

    post event_copy_path(event), params: { start_on: typo }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("Start date isn&#39;t a valid date.")
  end
end
