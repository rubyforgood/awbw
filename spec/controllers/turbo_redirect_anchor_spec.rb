require "rails_helper"

# fetch drops the #fragment from a redirect it follows, so an action that opts in hands
# a Turbo submission the anchored URL to visit instead of the redirect.
RSpec.describe ApplicationController, type: :controller do
  controller(ApplicationController) do
    skip_before_action :authenticate_user!
    skip_verify_authorized
    after_action :keep_redirect_anchor_for_turbo

    def create
      redirect_to params[:to], status: :see_other
    end
  end

  let(:turbo_accept) { "text/vnd.turbo-stream.html, text/html, application/xhtml+xml" }

  before do
    routes.draw { post "create" => "anonymous#create" }
  end

  it "answers a Turbo submission's anchored redirect with a visit to the anchored URL" do
    request.headers["Accept"] = turbo_accept
    post :create, params: { to: "/events/1/attendance#cell-3" }

    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq("text/vnd.turbo-stream.html")
    expect(response.headers["Location"]).to be_nil
    expect(response.body).to include('action="visit"')
    expect(response.body).to include('location="http://test.host/events/1/attendance#cell-3"')
  end

  it "keeps the plain redirect when the URL has no anchor" do
    request.headers["Accept"] = turbo_accept
    post :create, params: { to: "/events/1/attendance" }

    expect(response).to redirect_to("/events/1/attendance")
  end

  it "keeps the plain redirect for a non-Turbo submission" do
    post :create, params: { to: "/events/1/attendance#cell-3" }

    expect(response).to redirect_to("/events/1/attendance#cell-3")
  end

  it "keeps the plain redirect for a frame submission, which Turbo loads into the frame" do
    request.headers["Accept"] = turbo_accept
    request.headers["Turbo-Frame"] = "results"
    post :create, params: { to: "/events/1/attendance#cell-3" }

    expect(response).to redirect_to("/events/1/attendance#cell-3")
  end
end
