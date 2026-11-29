require "rails_helper"

RSpec.describe AffiliationServices::FollowAttendance do
  let(:zone) { Time.find_zone(Event::PROGRAM_ZONE) }
  let(:on_demand) { true }
  let(:event) do
    create(:event, facilitator_training: true, on_demand: on_demand,
                   start_date: zone.local(2026, 1, 1, 9), end_date: zone.local(2026, 12, 31, 17))
  end
  let(:registration) { create(:event_registration, event: event, status: "registered") }
  let(:person) { registration.registrant }
  let(:organization) { create(:organization) }
  let(:marked_on) { Date.new(2026, 3, 3) }
  let(:year_end) { Date.new(2026, 12, 31) }

  before do
    travel_to(zone.local(2026, 3, 3, 12))
    create(:event_registration_organization, event_registration: registration, organization: organization)
  end

  after { travel_back }

  def facilitator_rows
    person.affiliations.facilitators.where(organization: organization)
  end

  def row
    facilitator_rows.sole
  end

  it "creates nothing while they're only registered" do
    AffiliationServices::CreateFromRegistration.call(
      person: person, organization: organization, job_title: "Counselor", event_registration: registration
    )

    expect(person.affiliations.pluck(:title)).to eq([ "Counselor" ])
  end

  it "creates it the day they're marked attended, and says why" do
    registration.update!(status: "attended")

    expect(row).to have_attributes(start_date: marked_on, active?: true, event_registration_id: registration.id)
    expect(row.comments.map(&:topic)).to eq([ "Attendance" ])
  end

  it "uses the program's day when the server is already on the next one" do
    travel_to(zone.local(2026, 3, 3, 22))
    registration.update!(status: "attended")

    expect(row.start_date).to eq(marked_on)
  end

  it "takes the address their job affiliation there already has" do
    address = create(:address, addressable: organization)
    AffiliationServices::CreateFromRegistration.call(
      person: person, organization: organization, job_title: "Counselor", organization_address: address,
      event_registration: registration
    )
    registration.update!(status: "attended")

    expect(row.organization_address).to eq(address)
  end

  %w[registered incomplete_attendance no_show cancelled].each do |status|
    it "removes it when attended becomes #{status}" do
      registration.update!(status: "attended")
      travel_to(zone.local(2026, 4, 9, 12))
      registration.update!(status: status)

      expect(facilitator_rows).to be_empty
    end
  end

  it "creates it on the new day when marked attended again" do
    registration.update!(status: "attended")
    registration.update!(status: "registered")
    travel_to(zone.local(2026, 4, 9, 12))
    registration.update!(status: "attended")

    expect(row.start_date).to eq(Date.new(2026, 4, 9))
  end

  it "dates a row created by linking an org after they attended, and can take that back" do
    other = create(:organization)
    registration.update!(status: "attended")
    AffiliationServices::CreateFromRegistration.call(person: person, organization: other, event_registration: registration)
    expect(person.affiliations.facilitators.find_by!(organization: other).start_date).to eq(marked_on)

    registration.update!(status: "registered")
    expect(person.affiliations.facilitators).to be_empty
  end

  it "deletes it even when staff have edited it since" do
    registration.update!(status: "attended")
    row.update!(start_date: Date.new(2026, 2, 1))
    registration.update!(status: "registered")

    expect(facilitator_rows).to be_empty
  end

  it "adds nothing when they already have an open facilitator affiliation there" do
    by_hand = create(:affiliation, person: person, organization: organization, type: "facilitator", start_date: 1.year.ago.to_date)

    expect { registration.update!(status: "attended") }.not_to change { facilitator_rows.count }
    registration.update!(status: "registered")
    expect(by_hand.reload).to be_active
  end

  it "keeps the row on a transfer out, and when that transfer is undone" do
    registration.update!(status: "attended")
    registration.update!(status: "transferred_out")
    expect(row.start_date).to eq(marked_on)

    travel_to(zone.local(2026, 4, 9, 12))
    EventRegistrationServices::RevertTransfer.call(registration: registration)
    expect(row.start_date).to eq(marked_on)
  end

  it "holds back a typed Facilitator job title until they attend" do
    AffiliationServices::CreateFromRegistration.call(
      person: person, organization: organization, job_title: "Facilitator", event_registration: registration
    )
    expect(person.affiliations).to be_empty

    registration.update!(status: "attended")
    expect(person.affiliations.map { |a| [ a.display_title, a.start_date ] }).to eq([ [ "Facilitator", marked_on ] ])
  end

  it "moves an older on-demand row created at registration to the attended day" do
    waiting = create(:affiliation, person: person, organization: organization, type: "facilitator",
                                   start_date: year_end, event_registration: registration)

    expect { registration.update!(status: "attended") }.not_to change { facilitator_rows.count }
    expect(waiting.reload.start_date).to eq(marked_on)
  end

  it "ignores a registration for an event that isn't a facilitator training" do
    event.update!(facilitator_training: false)

    expect { registration.update!(status: "attended") }.not_to change { facilitator_rows.count }.from(0)
  end

  it "hands a row to this on-demand training dated to the day it was marked attended here" do
    live = create(:event, facilitator_training: true, start_date: zone.local(2026, 2, 1, 9), end_date: zone.local(2026, 2, 2, 17))
    first = create(:event_registration, event: live, registrant: person, status: "registered")
    create(:event_registration_organization, event_registration: first, organization: organization)
    first.update!(status: "attended")
    registration.update!(status: "attended")
    expect(row.event_registration_id).to eq(first.id)

    travel_to(zone.local(2026, 4, 9, 12))
    first.update!(status: "no_show")

    expect(row).to have_attributes(event_registration_id: registration.id, start_date: marked_on)
  end

  context "for a live training" do
    let(:on_demand) { false }

    it "creates it dated to the training, whenever they're marked attended" do
      registration.update!(status: "attended")

      expect(row.start_date).to eq(event.starts_on)
    end

    it "removes it when attendance is taken back" do
      registration.update!(status: "attended")
      registration.update!(status: "no_show")

      expect(facilitator_rows).to be_empty
    end

    it "deletes a row created at registration when attendance is taken back" do
      create(:affiliation, person: person, organization: organization, type: "facilitator",
                           start_date: event.starts_on, event_registration: registration)
      registration.update!(status: "attended")
      registration.update!(status: "no_show")

      expect(facilitator_rows).to be_empty
    end

    it "hands the row to another attended training there when attendance is taken back" do
      registration.update!(status: "attended")
      later = create(:event, facilitator_training: true, start_date: zone.local(2026, 3, 5, 9), end_date: zone.local(2026, 3, 6, 17))
      second = create(:event_registration, event: later, registrant: person, status: "registered")
      create(:event_registration_organization, event_registration: second, organization: organization)
      second.update!(status: "attended")

      registration.update!(status: "no_show")

      expect(row).to have_attributes(event_registration_id: second.id, start_date: later.starts_on, end_date: nil)
    end

    it "deletes the row when the other attended training came before it" do
      earlier = create(:event, facilitator_training: true, start_date: zone.local(2020, 3, 5, 9), end_date: zone.local(2020, 3, 6, 17))
      second = create(:event_registration, event: earlier, registrant: person, status: "attended")
      create(:event_registration_organization, event_registration: second, organization: organization)
      create(:affiliation, person: person, organization: organization, type: "facilitator",
                           start_date: earlier.starts_on, end_date: Date.new(2023, 1, 1), event_registration: second)
      registration.update!(status: "attended")

      registration.update!(status: "no_show")

      expect(facilitator_rows.map(&:end_date)).to eq([ Date.new(2023, 1, 1) ])
    end

    it "adds a second row beside one that ended in a real lapse, and keeps it when taken back" do
      lapsed = create(:affiliation, person: person, organization: organization, type: "facilitator",
                                    start_date: Date.new(2020, 1, 1), end_date: Date.new(2025, 1, 1))
      registration.update!(status: "attended")
      expect(facilitator_rows.count).to eq(2)

      registration.update!(status: "no_show")
      expect(facilitator_rows).to eq([ lapsed ])
    end

    it "adds a new row beside one reconciliation ended for an earlier training" do
      past = create(:event, facilitator_training: true, start_date: zone.local(2026, 1, 10, 9), end_date: zone.local(2026, 1, 11, 17))
      no_show = create(:event_registration, event: past, registrant: person, status: "no_show")
      create(:event_registration_organization, event_registration: no_show, organization: organization)
      older = create(:affiliation, person: person, organization: organization, type: "facilitator",
                                   start_date: Date.new(2020, 1, 1))
      end_as_legacy_reconciliation(older, event: past)

      registration.update!(status: "attended")
      expect(older.reload).not_to be_active
      expect(facilitator_rows.where(event_registration: registration).sole.start_date).to eq(event.starts_on)

      registration.update!(status: "no_show")
      expect(facilitator_rows).to eq([ older ])
    end

    it "deletes a pre-rule partial-attendance row it reopened when taken back to partial" do
      minted = create(:affiliation, person: person, organization: organization, type: "facilitator",
                                    start_date: event.starts_on, event_registration: registration)
      registration.update!(status: "incomplete_attendance")
      end_as_legacy_reconciliation(minted, event: event)
      registration.update!(status: "attended")
      expect(row).to be_active

      registration.update!(status: "incomplete_attendance")
      expect(facilitator_rows).to be_empty
    end

    it "creates one row per linked organization, deletes each when taken back, and leaves other orgs alone" do
      second_org = create(:organization)
      create(:event_registration_organization, event_registration: registration, organization: second_org)
      elsewhere = create(:affiliation, person: person, organization: create(:organization), type: "facilitator",
                                       start_date: Date.new(2020, 1, 1))
      registration.update!(status: "attended")
      expect(person.affiliations.facilitators.where.not(id: elsewhere.id).pluck(:organization_id))
        .to contain_exactly(organization.id, second_org.id)

      registration.update!(status: "no_show")
      expect(person.affiliations.facilitators).to eq([ elsewhere ])
    end

    it "deletes it when cancelled and creates it again when re-marked attended" do
      registration.update!(status: "attended")
      registration.update!(status: "cancelled")
      expect(facilitator_rows).to be_empty

      registration.update!(status: "attended")
      expect(row.start_date).to eq(event.starts_on)
    end

    it "reopens a row reconciliation ended for this training, adding none" do
      past = create(:event, facilitator_training: true, start_date: zone.local(2026, 2, 1, 9), end_date: zone.local(2026, 2, 2, 17))
      no_show = create(:event_registration, event: past, registrant: person, status: "no_show")
      create(:event_registration_organization, event_registration: no_show, organization: organization)
      older = create(:affiliation, person: person, organization: organization, type: "facilitator",
                                   start_date: Date.new(2024, 1, 1))
      end_as_legacy_reconciliation(older, event: past)
      expect(older.reload).not_to be_active

      expect { no_show.update!(status: "attended") }.not_to change { facilitator_rows.count }
      expect(older.reload).to have_attributes(active?: true, end_date: nil)
    end

    it "keeps a row it reopened open when attendance is taken back" do
      past = create(:event, facilitator_training: true, start_date: zone.local(2026, 2, 1, 9), end_date: zone.local(2026, 2, 2, 17))
      no_show = create(:event_registration, event: past, registrant: person, status: "no_show")
      create(:event_registration_organization, event_registration: no_show, organization: organization)
      older = create(:affiliation, person: person, organization: organization, type: "facilitator",
                                   start_date: Date.new(2024, 1, 1))
      end_as_legacy_reconciliation(older, event: past)

      no_show.update!(status: "attended")
      no_show.update!(status: "no_show")

      expect(older.reload).to have_attributes(active?: true, end_date: nil)
    end
  end

  context "for a registration transferred in" do
    let(:on_demand) { false }
    let(:base_event) { create(:event, facilitator_training: true, start_date: zone.local(2025, 6, 1, 9), end_date: zone.local(2025, 6, 2, 17)) }
    let(:base) { create(:event_registration, event: base_event, registrant: person, status: "transferred_out") }
    let!(:left_behind) do
      create(:affiliation, person: person, organization: organization, type: "facilitator",
                           start_date: base_event.starts_on, event_registration: base)
    end

    before { registration.update!(transferred_from_registration: base) }

    it "moves the row left on the base registration here when marked attended" do
      registration.update!(status: "attended")

      expect(row).to eq(left_behind)
      expect(row).to have_attributes(event_registration_id: registration.id, start_date: event.starts_on)
    end

    it "deletes the base registration's row when taken out of attended" do
      registration.update_column(:status, "attended")
      registration.update!(status: "no_show")

      expect(facilitator_rows).to be_empty
    end

    it "leaves the base registration's row at an organization this one doesn't link" do
      elsewhere = create(:organization)
      other_row = create(:affiliation, person: person, organization: elsewhere, type: "facilitator",
                                       start_date: base_event.starts_on, event_registration: base)
      registration.update!(status: "attended")
      registration.update!(status: "no_show")

      expect(other_row.reload).to have_attributes(active?: true, event_registration_id: base.id)
    end
  end
end
