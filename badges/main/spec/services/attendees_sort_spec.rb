require "rails_helper"

RSpec.describe AttendeesSort do
  let(:recent_training) { create(:event, facilitator_training: true, start_date: Date.new(2026, 5, 1)) }
  let(:older_training) { create(:event, facilitator_training: true, start_date: Date.new(2024, 5, 1)) }
  let!(:ada) { create(:person, first_name: "Ada", last_name: "Lovelace") }
  let!(:zed) { create(:person, first_name: "Zed", last_name: "Aardvark") }
  let!(:ada_registration) { create(:event_registration, event: recent_training, registrant: ada, status: "attended") }
  let!(:zed_registration) { create(:event_registration, event: older_training, registrant: zed, status: "attended") }
  let(:registrations) { EventRegistration.where(status: "attended") }
  let(:people) { Person.where(id: [ ada.id, zed.id ]).order(:first_name) }

  def sorted(sort, direction)
    described_class.new(people, registrations:).apply(sort, direction).to_a
  end

  def expect_order(sort, asc:)
    expect(sorted(sort, "asc")).to eq(asc)
    expect(sorted(sort, "desc")).to eq(asc.reverse)
  end

  it "sorts by last name" do
    expect_order("last", asc: [ zed, ada ])
  end

  it "sorts by the latest event attended" do
    expect_order("events", asc: [ zed, ada ])
  end

  it "sorts by a linked organization's name, blanks first ascending" do
    create(:event_registration_organization, event_registration: zed_registration, organization: create(:organization, name: "Acme"))

    expect_order("organization", asc: [ ada, zed ])
  end

  it "sorts by program status at the linked event, New before Ongoing" do
    ongoing_org = create(:organization, name: "Ongoing org")
    create(:affiliation, :facilitator, organization: ongoing_org, start_date: Date.new(2020, 1, 1))
    create(:event_registration_organization, event_registration: ada_registration, organization: ongoing_org)
    create(:event_registration_organization, event_registration: zed_registration, organization: create(:organization, name: "New org"))

    expect_order("program_status", asc: [ zed, ada ])
  end

  it "sorts by best affiliation status, Active before Inactive" do
    create(:affiliation, person: ada, inactive: true, start_date: Date.new(2020, 1, 1), end_date: Date.new(2021, 1, 1))
    create(:affiliation, person: zed, start_date: Date.new(2020, 1, 1))

    expect_order("affiliation_status", asc: [ zed, ada ])
  end

  it "sorts by location label" do
    create(:address, addressable: ada, state: "WA", inactive: false)
    create(:address, addressable: zed, state: "CA", inactive: false)

    expect_order("location", asc: [ zed, ada ])
  end

  it "sorts scholarship recipients last ascending" do
    award = create(:scholarship, recipient: zed, amount_cents: 1_000, grant: create(:grant))
    create(:allocation, source: award, allocatable: zed_registration, amount: 1_000)

    expect_order("scholarship", asc: [ ada, zed ])
  end

  it "sorts CE registrants last ascending" do
    create(:continuing_education_registration, event_registration: zed_registration)

    expect_order("ce", asc: [ ada, zed ])
  end

  it "ignores registrations outside the in-scope registrations" do
    create(:continuing_education_registration, event_registration: zed_registration)
    scoped = described_class.new(people, registrations: EventRegistration.where(id: ada_registration.id))

    expect(scoped.apply("ce", "desc").to_a).to eq([ ada, zed ])
  end
end
