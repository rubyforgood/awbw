require "rails_helper"

RSpec.describe "Person profile events section", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:owner_user) { create(:user, :with_person) }
  let(:person) { owner_user.person }

  before { sign_in admin }

  # The section lazy-loads via a Turbo Frame, so request it the way the frame does.
  def get_events_section
    get person_path(person, section: "events"),
        headers: { "Turbo-Frame" => "person_events_section" }
  end

  def registration_for(event_title, status:, published: true)
    event = create(:event, title: event_title, published: published)
    create(:event_registration, registrant: person, event: event, status: status)
  end

  it "shows an attended registration without a status badge or wash" do
    registration = registration_for("Attended Event", status: "attended")

    get_events_section

    expect(response).to be_successful
    dates = Time.use_zone(admin.time_zone) { registration.event.decorate.short_date_range }
    expect(response.body).to include("Attended Event", dates)
    expect(response.body).not_to include("bg-violet-100")
  end

  it "flags a registration whose attendance isn't complete for an admin" do
    registration_for("Upcoming Event", status: "registered")
    registration_for("Partial Event", status: "incomplete_attendance")

    get_events_section

    expect(response.body).to include("Upcoming Event", "Registered")
    expect(response.body).to include("Partial Event", "Incomplete attendance")
    expect(response.body).to include("bg-violet-100")
  end

  it "shows a reconciled-away registration to an admin, flagged with its status" do
    registration_for("Missed Event", status: "no_show")

    get_events_section

    expect(response.body).to include("Missed Event")
    expect(response.body).to include("No show")
    expect(response.body).to include("bg-violet-100")
  end

  it "flags a cancelled registration with its status for an admin" do
    registration_for("Dropped Event", status: "cancelled")

    get_events_section

    expect(response.body).to include("Dropped Event")
    expect(response.body).to include("Cancelled")
  end

  it "still shows the reconciled-away registration, flagged, to the owner viewing their own profile" do
    sign_in owner_user
    registration_for("Missed Event", status: "no_show")

    get_events_section

    expect(response.body).to include("Missed Event")
    expect(response.body).to include("No show")
  end

  it "shows everyone else only the events the person attended" do
    create(:affiliation, :facilitator, person: person)
    person.update!(profile_is_searchable: true, profile_show_events_registered: true)
    sign_in create(:user, :facilitator)
    registration_for("Attended Event", status: "attended")
    registration_for("Upcoming Event", status: "registered")
    registration_for("Partial Event", status: "incomplete_attendance")
    registration_for("Missed Event", status: "no_show")

    get_events_section

    expect(response.body).to include("Attended Event")
    expect(response.body).not_to include("Upcoming Event", "Partial Event", "Missed Event")
  end

  it "shows a past attended event to everyone else" do
    create(:affiliation, :facilitator, person: person)
    person.update!(profile_is_searchable: true, profile_show_events_registered: true)
    sign_in create(:user, :facilitator)
    event = create(:event, :ended, :published, title: "Past Event")
    create(:event_registration, registrant: person, event: event, status: "attended")

    get_events_section

    expect(response.body).to include("Past Event")
  end

  it "hides an unpublished event from everyone but admins" do
    registration_for("Draft Event", status: "attended", published: false)

    get_events_section
    expect(response.body).to include("Draft Event", "Unpublished", "admin-only bg-blue-100")

    sign_in owner_user
    get_events_section
    expect(response.body).not_to include("Draft Event")
  end

  it "shows an invite-only event only to the person and admins" do
    create(:affiliation, :facilitator, person: person)
    person.update!(profile_is_searchable: true, profile_show_events_registered: true)
    event = create(:event, :published, :invite_only, title: "Private Retreat")
    create(:event_registration, registrant: person, event: event, status: "attended")

    get_events_section
    expect(response.body).to include("Private Retreat")

    sign_in owner_user
    get_events_section
    expect(response.body).to include("Private Retreat")

    sign_in create(:user, :facilitator)
    get_events_section
    expect(response.body).not_to include("Private Retreat")
  end

  it "links other viewers to the event page, never the registrant's ticket" do
    create(:affiliation, :facilitator, person: person)
    person.update!(profile_is_searchable: true, profile_show_events_registered: true)
    registration = registration_for("Attended Event", status: "attended")
    sign_in create(:user, :facilitator)

    get_events_section

    expect(response.body).to include(event_path(registration.event))
    expect(response.body).not_to include(registration.slug)
  end

  it "links the person to their own ticket" do
    registration = registration_for("Attended Event", status: "attended")
    sign_in owner_user

    get_events_section

    expect(response.body).to include(registration_ticket_path(registration.slug))
  end
end
