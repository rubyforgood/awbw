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

    it "renders the organization's sectors and training counts" do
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
      expect(page.text).to include("Harbor House", "501c3/nonprofit", "Housing", "Jordan Sample")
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

    it "links every count to a list holding exactly the records it counts" do
      elsewhere = create(:organization)
      live = create(:event, facilitator_training: true)
      on_demand = create(:event, facilitator_training: true, on_demand: true)
      both, online, untrained, left, staff = create_list(:person, 5)
      [ both, online, untrained ].each { |person| create(:affiliation, :facilitator, person:, organization:, start_date: 1.year.ago) }
      create(:affiliation, title: "Director", person: staff, organization:, start_date: 1.year.ago)
      create(:affiliation, :facilitator, person: left, organization:, start_date: 3.years.ago, end_date: 1.year.ago)
      create(:affiliation, :facilitator, person: left, organization: elsewhere, start_date: 1.year.ago)
      [ [ both, live ], [ both, on_demand ], [ online, on_demand ], [ left, live ] ].each do |registrant, event|
        create(:event_registration, registrant:, event:, status: "attended")
      end
      create(:event_registration, registrant: untrained, event: live, status: "registered")
      [ both, left ].each { |person| create(:membership, person:) }
      create(:membership, :renewal_off, person: online)
      [ both, staff ].each { |person| create(:membership, person:, start_date: 2.years.ago.to_date) }
      create(:membership, person: staff, start_date: 4.years.ago.to_date)

      get organization_snapshot_path(organization)
      counts = [ "Facilitators", "Memberships" ].flat_map { |heading| snapshot_section(heading).css("a").to_a }
                                                .map { |link| [ link["aria-label"] || link.text, link["href"], link.text.to_i ] }

      expect(counts.map(&:first)).to eq([ "1 ended", "3 Active", "1 2-day trained", "2 On-demand trained", "1 No training",
                                          "1 ended", "2 Active", "1 Renewing", "1 Ending, renewal off" ])
      counts.each do |label, href, count|
        people = href.start_with?(people_path)
        get href, headers: { "Turbo-Frame" => people ? "people_results" : "memberships_results" }
        listed = people ? response.body[/People \((\d+)/, 1] : response.body[/(\d+) memberships?\b/, 1]
        expect(listed.to_i).to eq(count), "#{label} listed #{listed.inspect}"

        get href
        expect(Nokogiri::HTML(response.body).at_css("a[href='#{organization_snapshot_path(organization)}']").text).to eq("← Harbor House snapshot")
      end
    end

    it "returns from a count's list to the page it was opened on, with the organization's row highlighted" do
      create(:affiliation, :facilitator, organization:, start_date: 1.year.ago)
      origin = organizations_path(query: "harbor")
      stream = { "Accept" => "text/vnd.turbo-stream.html", "Referer" => "http://www.example.com#{origin}" }

      get organization_snapshot_path(organization), headers: stream
      count_link = Nokogiri::HTML(response.body).at_css("a[aria-label='1 Active']")["href"]
      get count_link
      back_link = Nokogiri::HTML(response.body).css("a").find { |link| link.text == "← Back" }["href"]

      expect(back_link).to eq("#{origin}&highlight_organization=#{organization.id}#organization-row-#{organization.id}")
      get back_link.split("#").first, headers: { "Turbo-Frame" => "organizations_results" }
      row = Nokogiri::HTML(response.body).at_css("tr#organization-row-#{organization.id}")
      expect(row["class"].split).to include("bg-yellow-50", "ring-yellow-500")
    end

    it "highlights the organization on the affiliations list and a person's profile and edit page" do
      person = create(:person)
      create(:affiliation, :facilitator, person:, organization:, start_date: 1.year.ago)
      create(:affiliation, :facilitator, person:, organization: create(:organization), start_date: 1.year.ago)
      highlight = { highlight_organization: organization.id }
      ringed = ->(nodes) { nodes.select { |node| node["class"].to_s.split.include?("ring-yellow-500") } }

      get affiliations_path(highlight), headers: { "Turbo-Frame" => "affiliations_results" }
      expect(ringed.(Nokogiri::HTML(response.body).css(".aff-row")).map(&:text).join).to include("Harbor House")

      get person_path(person, highlight)
      expect(response.body).to include(CGI.escapeHTML(person_path(person, section: "affiliations", **highlight)))
      get person_path(person, section: "affiliations", **highlight), headers: { "Turbo-Frame" => "person_affiliations_section" }
      expect(ringed.(Nokogiri::HTML(response.body).css("div")).map(&:text)).to contain_exactly(a_string_including("Harbor House"))

      get edit_person_path(person, highlight)
      expect(ringed.(Nokogiri::HTML(response.body).css(".nested-fields")).map(&:text)).to contain_exactly(a_string_including("Harbor House"))
    end

    it "falls back to the snapshot page when the origin is off-site" do
      get people_path(organization_id: organization.id, return_to: "organization_snapshot", return_path: "//evil.example/x")

      expect(Nokogiri::HTML(response.body).css("a").find { |link| link.text == "← Harbor House snapshot" }["href"])
        .to eq(organization_snapshot_path(organization))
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
      expect(response.body).to include("Never active", "None listed by active facilitators")
      expect(tile_counts("Memberships")).to eq("Active" => "0", "Renewing" => "0", "Ending, renewal off" => "0")
      expect(snapshot_section("Memberships").text).not_to include("ended")
      expect(snapshot_section("Facilitators").text).not_to include("ended")
      expect(response.body).not_to include("Primary contact")
      expect(response.body).not_to include("Facilitators since")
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
