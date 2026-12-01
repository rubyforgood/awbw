require "rails_helper"

RSpec.describe "Funder impact pages", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:funder) { create(:organization, name: "Bright Futures Foundation") }
  let(:grant) { create(:grant, name: "Healing Arts Fund", funder: funder) }
  let(:recipient) { create(:person, first_name: "Robin", last_name: "Example") }
  let(:link) { FunderLink.for(funder) }

  before { create(:scholarship, grant: grant, recipient: recipient) }

  describe "GET /funders" do
    it "lists each funder, linking to its private pages" do
      sign_in admin
      get funders_path

      expect(response).to be_successful
      expect(response.body).to include("Bright Futures Foundation", "Healing Arts Fund", funder_page_grant_path(link.slug, grant))
    end

    it "is admin-only" do
      sign_in create(:user)
      get funders_path
      expect(response).to redirect_to(root_path)
    end
  end

  describe "GET /funder/:slug" do
    it "opens a one-grant funder's grant page for anyone with the link, without the admin share box" do
      get funder_page_path(link.slug)

      expect(response).to be_successful
      expect(response.headers["X-Robots-Tag"]).to include("noindex")
      expect(response.body).to include("Healing Arts Fund", recipient.name)
      expect(response.body).not_to include(link.access_code)
    end

    it "lists the grants of a funder with several" do
      create(:grant, name: "Second Fund", funder: funder)
      get funder_page_path(link.slug)

      expect(response.body).to include("Thank you", "Healing Arts Fund", "Second Fund")
    end

    it "shows admins the link and code to send" do
      sign_in admin
      get funder_page_path(link.slug)

      expect(response.body).to include("Send this to the funder", link.access_code)
    end

    it "is not found for an unknown slug" do
      get funder_page_path("nope")
      expect(response).to have_http_status(:not_found)
    end

    it "only shows the funder's own grants" do
      other = create(:grant, funder: create(:organization))
      get funder_page_grant_path(link.slug, other)
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "person pages" do
    let!(:story) { create(:story, :published, author: recipient, funder_only: true, title: "Only for the funder") }

    it "asks for the code before showing their stories" do
      get funder_page_person_path(link.slug, grant, recipient)

      expect(response).to be_successful
      expect(response.body).to include(recipient.name, "Access code", "Photo opens with the code")
      expect(response.body).not_to include("Only for the funder")
    end

    it "keeps stories on the grant page locked too" do
      get funder_page_grant_path(link.slug, grant)

      expect(response.body).to include(recipient.name, "Access code")
      expect(response.body).not_to include("Only for the funder")
    end

    it "opens them once the code is entered" do
      post funder_page_unlock_path(link.slug), params: { access_code: link.access_code.downcase, return_to: funder_page_person_path(link.slug, grant, recipient) }
      expect(response).to redirect_to(funder_page_person_path(link.slug, grant, recipient))

      follow_redirect!
      expect(response.body).to include("Only for the funder", "Funder only")
    end

    it "stays locked after a wrong code" do
      post funder_page_unlock_path(link.slug), params: { access_code: "WRONG1" }
      get funder_page_person_path(link.slug, grant, recipient)

      expect(response.body).not_to include("Only for the funder")
    end

    it "opens them for admins without a code" do
      sign_in admin
      get funder_page_person_path(link.slug, grant, recipient)

      expect(response.body).to include("Only for the funder")
    end

    it "is not found for someone the grant didn't fund" do
      get funder_page_person_path(link.slug, grant, create(:person))
      expect(response).to have_http_status(:not_found)
    end
  end
end
