require "rails_helper"

RSpec.describe "Dates with a typo year", type: :request do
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
    expect(flash[:alert]).to eq("Start date isn't a valid date.")
  end

  it "re-renders the event form with the saved start date instead of crashing" do
    event = create(:event, start_date: 12.days.from_now.noon)
    saved = event.start_date.strftime("%Y-%m-%d")

    patch event_path(event), params: { event: { title: "Edited", start_date_date: typo } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("must have a year between 1900 and 2100")
    expect(Capybara.string(response.body).find("input[name='event[start_date_date]']").value).to eq(saved)
    expect(response.body).not_to include("can&#39;t be before the start date")
    expect(event.reload.title).not_to eq("Edited")
  end

  it "re-renders the feature form with the saved release date" do
    feature = create(:feature, released_on: Date.new(2026, 6, 1))

    patch feature_path(feature), params: { feature: { released_on: typo } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(Capybara.string(response.body).find("input[name='feature[released_on]']")[:value]).to eq("2026-06-01")
  end
end
