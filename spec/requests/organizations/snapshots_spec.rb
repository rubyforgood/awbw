require "rails_helper"

RSpec.describe "Organization snapshots", type: :request do
  around do |example|
    Time.use_zone("Pacific Time (US & Canada)") { freeze_time { example.run } }
  end

  let(:organization) { create(:organization, name: "Harbor House", organization_type: "501c3/nonprofit") }

  def tile_counts(heading)
    snapshot_section(heading).css("dl > div").to_h { |tile| [ tile.at_css("dt").text, tile.at_css("dd").text ] }
  end

  def snapshot_section(heading)
    Nokogiri::HTML(response.body).css("section").find { |node| node.at_css("h2")&.text == heading }
  end

  context "as an admin" do
    before { sign_in create(:user, :admin) }

    it "renders the organization's sectors, training counts and on-demand spots" do
      facilitator = create(:person, first_name: "Jordan", last_name: "Sample")
      create(:affiliation, :facilitator, person: facilitator, organization:, primary_contact: true, start_date: 1.year.ago)
      create(:sectorable_item, sectorable: facilitator, sector: create(:sector, :published, name: "Housing"), is_primary: true)
      registration = create(:event_registration, registrant: facilitator, status: "attended",
                            event: create(:event, facilitator_training: true))
      registration.organizations << organization

      get organization_snapshot_path(organization)

      page = Nokogiri::HTML(response.body)
      expect(response).to have_http_status(:ok)
      expect(tile_counts("Facilitators")).to eq("Active" => "1", "2-day trained" => "1", "On-demand trained" => "0", "No training" => "0")
      expect(page.text).to include("Harbor House", "501c3/nonprofit", "10 left", "Housing", "Jordan Sample")
    end

    it "counts active, renewing and ending memberships, and who has ended" do
      ended, ending, *renewing = create_list(:person, 4)
      [ ended, ending, *renewing ].each { |person| create(:affiliation, :facilitator, person:, organization:, start_date: 1.year.ago) }
      create(:membership, person: ended, start_date: 2.years.ago.to_date)
      create(:membership, :renewal_off, person: ending)
      renewing.each { |person| create(:membership, person:) }
      2.times { create(:affiliation, :facilitator, organization:, start_date: 3.years.ago, end_date: 1.year.ago) }

      get organization_snapshot_path(organization)

      expect(tile_counts("Memberships")).to eq("Active" => "3", "Renewing" => "2", "Ending, renewal off" => "1")
      expect(snapshot_section("Memberships").text).to include("1 ended")
      expect(snapshot_section("Facilitators").text).to include("2 ended")
    end

    it "shows how long the organization has facilitated and been connected" do
      organization.update!(connected_on: Date.new(2015, 3, 1))
      create(:affiliation, :facilitator, organization:, start_date: Date.new(2018, 6, 1))

      get organization_snapshot_path(organization)

      text = Nokogiri::HTML(response.body).text.squish
      expect(text).to include("Facilitators since Jun 2018")
      expect(text).to match(/Created \w+ \d+, \d{4} · Connected since Mar 2015/)
    end

    it "renders an organization with nothing on file" do
      get organization_snapshot_path(organization)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Never active", "0 left", "None listed by active facilitators")
      expect(tile_counts("Memberships")).to eq("Active" => "0", "Renewing" => "0", "Ending, renewal off" => "0")
      expect(snapshot_section("Memberships").text).not_to include("ended")
      expect(snapshot_section("Facilitators").text).not_to include("ended")
      expect(response.body).not_to include("Primary contact")
      expect(response.body).not_to include("Facilitators since")
    end

    it "says how far over its spots an organization is" do
      event = create(:event, facilitator_training: true, on_demand: true)
      create(:event_registration, event:, status: "attended").organizations << organization

      get organization_snapshot_path(organization)

      expect(response.body).to include("Over by 1")
    end

    it "answers a turbo stream request by filling the snapshot mount with the dialog" do
      get organization_snapshot_path(organization), headers: { "Accept" => "text/vnd.turbo-stream.html" }

      expect(response.media_type).to eq("text/vnd.turbo-stream.html")
      expect(response.body).to include('<turbo-stream action="update" target="modal_mount">')
      expect(response.body).to include('aria-labelledby="organization_snapshot_title"')
      expect(response.body).to include(edit_organization_path(organization))
    end

    it "offers the snapshot on the index card, profile heading and edit heading" do
      trigger = "a[href='#{organization_snapshot_path(organization)}']"

      get organizations_path, headers: { "Turbo-Frame" => "organizations_results" }
      expect(Nokogiri::HTML(response.body).at_css(trigger)).to be_present

      get organization_path(organization)
      expect(Nokogiri::HTML(response.body).at_css("h1 #{trigger}")).to be_present

      get edit_organization_path(organization)
      expect(Nokogiri::HTML(response.body).at_css("h1 #{trigger}")).to be_present
    end
  end

  context "as a facilitator" do
    before { sign_in create(:user, :facilitator) }

    it "redirects away instead of rendering the snapshot" do
      get organization_snapshot_path(organization)

      expect(response).to redirect_to(root_path)
    end

    it "leaves the trigger off the index cards" do
      create(:affiliation, :facilitator, organization:, start_date: 1.year.ago)

      get organizations_path, headers: { "Turbo-Frame" => "organizations_results" }

      expect(response.body).to include("Harbor House")
      expect(response.body).not_to include(organization_snapshot_path(organization))
    end
  end
end
