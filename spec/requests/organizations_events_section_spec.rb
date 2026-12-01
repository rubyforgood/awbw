require "rails_helper"

RSpec.describe "Organization profile events-attended section", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:organization) { create(:organization) }

  before { sign_in admin }

  # The section lazy-loads via a Turbo Frame, so request it the way the frame does.
  def get_events_section
    get organization_path(organization, section: "events"),
        headers: { "Turbo-Frame" => "organization_events_section" }
  end

  # A registration is linked to the organization the registrant submitted on the
  # form (or that an admin connected), which is what surfaces the event on the
  # organization profile.
  def register(event:, status: "registered")
    person = create(:person)
    create(:affiliation, organization: organization, person: person)
    registration = create(:event_registration, registrant: person, event: event, status: status)
    registration.event_registration_organizations.create!(organization: organization)
    registration
  end

  it "shows an event a member attended without a status badge or wash" do
    event = create(:event, :published, title: "Trauma-Informed Art Day")
    register(event: event, status: "attended")

    get_events_section

    expect(response).to be_successful
    expect(response.body).to include("Trauma-Informed Art Day")
    expect(response.body).not_to include("admin-only")
  end

  it "flags an event no member attended for an admin, with each status" do
    event = create(:event, title: "Upcoming Workshop")
    register(event: event, status: "registered")
    register(event: event, status: "no_show")

    get_events_section

    expect(response.body).to include("Upcoming Workshop", "Registered", "No show", "admin-only")
  end

  it "shows everyone else only events a member attended" do
    sign_in create(:user, :facilitator)
    register(event: create(:event, :published, title: "Attended Workshop"), status: "attended")
    register(event: create(:event, :published, title: "Upcoming Workshop"), status: "registered")
    register(event: create(:event, :published, title: "Partial Workshop"), status: "incomplete_attendance")
    register(event: create(:event, :published, title: "Missed Workshop"), status: "no_show")

    get_events_section

    expect(response.body).to include("Attended Workshop")
    expect(response.body).not_to include("Upcoming Workshop", "Partial Workshop", "Missed Workshop")
  end

  it "lists each event once even when several members attended it" do
    event = create(:event, title: "Shared Event")
    register(event: event, status: "attended")
    register(event: event, status: "attended")

    get_events_section

    # One card, not one per registration (the title renders as a ">Shared Event" node).
    expect(response.body.scan(/>\s*Shared Event/).size).to eq(1)
  end

  it "shows a past event a member attended to a facilitator" do
    sign_in create(:user, :facilitator)
    register(event: create(:event, :ended, :published, title: "Past Workshop"), status: "attended")

    get_events_section

    expect(response.body).to include("Past Workshop")
  end

  it "hides an unpublished event from everyone but admins" do
    register(event: create(:event, published: false, title: "Draft Workshop"), status: "attended")

    get_events_section
    expect(response.body).to include("Draft Workshop", "Unpublished", "admin-only bg-blue-100")

    sign_in create(:user, :facilitator)
    get_events_section
    expect(response.body).not_to include("Draft Workshop")
  end

  it "shows the org program-status chip beside the name in an admin-only wrapper" do
    create(:affiliation, organization: organization, person: create(:person), type: "facilitator", start_date: 1.year.ago, end_date: nil)

    get organization_path(organization)

    chip_wrapper = Capybara.string(response.body).find("##{EventParticipationHelper::PROGRAM_STATUS_ANCHOR}")
    expect(chip_wrapper[:class]).to include("admin-only")
    expect(chip_wrapper).to have_text("Active")
  end

  it "renders the section heading and lazy frame on the profile page" do
    get organization_path(organization)

    expect(response.body).to include("Events attended")
    expect(response.body).to include("organization_events_section")
  end
end
