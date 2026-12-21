require "rails_helper"

# The annual-reporting page: organizations by program status at each facilitator
# training, with year totals. See ADR-0001 D4/D8.
RSpec.describe "Events program-status report", type: :request do
  let(:admin) { create(:user, :admin) }
  let!(:training) do
    create(:event, title: "Trauma-Informed Onsite", abbreviation: "TOS205",
                   facilitator_training: true, start_date: Date.new(2026, 3, 1), end_date: Date.new(2026, 3, 2))
  end
  let!(:established) { create(:organization, name: "Established Program") }

  def represent(organization, event)
    registration = create(:event_registration, event: event, registrant: create(:person), status: "attended")
    registration.event_registration_organizations.create!(organization: organization)
  end

  before do
    create(:affiliation, organization: established, person: create(:person),
                         type: "facilitator", start_date: Date.new(2019, 5, 1))
    represent(established, training)
    sign_in admin
  end

  it "lists each training with its organizations split by status on the training's date" do
    get program_statuses_events_path

    expect(response).to be_successful
    expect(response.body).to include("TOS205")
    # The date every verdict in the row was judged on.
    expect(response.body).to include("Mar 1, 2026")
    expect(response.body).to include("Distinct organizations")
  end

  it "excludes events that aren't facilitator trainings" do
    social = create(:event, title: "Zibberpicnic Social", facilitator_training: false, start_date: Date.new(2026, 4, 1))
    represent(established, social)

    get program_statuses_events_path

    # Only the report card — the event filter's select lists every event by name.
    report = Capybara.string(response.body).find("#program-status-report")
    expect(report).to have_text("TOS205")
    expect(report).to have_no_text("Zibberpicnic")
  end

  it "counts attended registrations unless another attendance outcome is chosen" do
    registered_only = create(:organization, name: "Registered Only")
    registration = create(:event_registration, event: training, registrant: create(:person), status: "registered")
    registration.event_registration_organizations.create!(organization: registered_only)

    organization_total = -> { Capybara.string(response.body).first("#program-status-report tbody tr:last-child td:last-child").text }

    get program_statuses_events_path
    expect(organization_total.call).to eq("1")

    get program_statuses_events_path(attendance_status: EventRegistration::FILTER_ALL)
    expect(organization_total.call).to eq("2")
  end

  it "narrows to live or on-demand trainings" do
    on_demand = create(:event, title: "Quillfern On Demand", abbreviation: "QOD1", facilitator_training: true,
                               on_demand: true, start_date: Date.new(2026, 5, 1), end_date: Date.new(2026, 5, 1))
    represent(established, on_demand)

    get program_statuses_events_path(event_type: "live")

    report = Capybara.string(response.body).find("#program-status-report")
    expect(report).to have_text("TOS205")
    expect(report).to have_no_text("QOD1")
  end

  it "shows new vs returning attendees beside the program status card on the reports hub" do
    get reports_events_path(period: "all_time")

    expect(response.body).to include("New vs returning attendees", "First-timer", "Returnee", "counts as a past training")
    expect(response.body.index("New vs returning attendees")).to be < response.body.index("program-status-hub-chart")
  end

  it "narrows only the status cards on the reports hub by attendance" do
    registered_only = create(:organization, name: "Registered Only")
    registration = create(:event_registration, event: training, registrant: create(:person), status: "registered")
    registration.event_registration_organizations.create!(organization: registered_only)

    get reports_events_path(period: "all_time", attendance_status: EventRegistration::FILTER_ALL)

    expect(response.body).to include("2 organization-trainings", "2 person-events")
    expect(response.body).to include(CGI.escapeHTML(program_statuses_events_path(attendance_status: EventRegistration::FILTER_ALL, time_period: "all_time")))
    attendees_links = Capybara.string(response.body).all(:link, "Attendees →").map { |link| link[:href] }
    expect(attendees_links).to be_present
    expect(attendees_links).to all(satisfy { |href| href.exclude?("attendance_status") })
  end

  it "opens the Attendees tab on the same attendance outcome the report counts" do
    get program_statuses_events_path

    attendees_tab = Capybara.string(response.body).find("nav[aria-label='Report views']").find_link("Attendees")[:href]
    expect(Rack::Utils.parse_query(URI(attendees_tab).query)["attendance_status"]).to eq("attended")
  end

  it "counts active registrations, and names and counts the people tile by the attendance filter" do
    registration = create(:event_registration, event: training, registrant: create(:person), status: "no_show")
    registration.event_registration_organizations.create!(organization: create(:organization))

    get reports_events_path(period: "all_time", attendance_status: "no_show")

    participation = Capybara.string(response.body).find("h3", text: "Participation").ancestor("div.rounded-xl")
    expect(participation).to have_text("Active registrations 1 (1 inactive)", normalize_ws: true)
    expect(participation).to have_text("No shows 1", normalize_ws: true)
  end

  it "adds the training split to new vs returning attendees when trainings are chosen" do
    get reports_events_path(period: "all_time")
    expect(response.body).not_to include("Returning trainee")

    get reports_events_path(period: "all_time", event_type: "trainings")
    expect(response.body).to include("First training", "Returning trainee")
  end

  it "is reachable from the reports hub" do
    get reports_events_path

    expect(response.body).to include("Program status")
    expect(response.body).to include(program_statuses_events_path)
  end

  it "is refused to a signed-out visitor" do
    sign_out admin

    get program_statuses_events_path

    expect(response).to redirect_to(new_user_session_path)
  end
end
