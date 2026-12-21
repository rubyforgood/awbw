require "rails_helper"

RSpec.describe FacilitatorCounts do
  let(:la_org) { create(:organization) }
  let(:other_org) { create(:organization) }
  let(:first_person) { create(:person) }
  let(:second_person) { create(:person) }

  before do
    create(:address, addressable: la_org, locality: Address::LA_CITY, state: "CA", country: Address::DEFAULT_COUNTRY, primary: true)
    create(:address, addressable: other_org, locality: Address::OUTSIDE_CA, state: "NY", country: Address::DEFAULT_COUNTRY, primary: true)
  end

  def fa(person, organization, start_date, end_date = nil)
    create(:affiliation, type: "facilitator", person: person, organization: organization,
                         start_date: start_date, end_date: end_date)
  end

  def row(year) = described_class.new.row(year)

  it "counts people and programs whose facilitator affiliation ran during the year" do
    fa(first_person, la_org, Date.new(2020, 3, 1), Date.new(2022, 6, 30))
    fa(second_person, other_org, Date.new(2022, 1, 1))

    expect(row(2021)).to have_attributes(facilitators: 1, la_facilitators: 1, programs: 1, la_programs: 1, states: 1)
    expect(row(2022)).to have_attributes(facilitators: 2, la_facilitators: 1, programs: 2, la_programs: 1, states: 2, started: 1)
    expect(row(2023)).to have_attributes(facilitators: 1, la_facilitators: 0, programs: 1)
  end

  it "counts new facilitators only in the year their first facilitator affiliation started" do
    fa(first_person, la_org, Date.new(2019, 3, 1))
    fa(first_person, other_org, Date.new(2021, 3, 1))
    fa(second_person, other_org, Date.new(2021, 6, 1))

    expect(row(2021)).to have_attributes(new_facilitators: 1, started: 2)
    newcomers = Affiliation.search_by_params({ kind: "facilitator", start_year: "2021", first_year: "2021" })
    expect(newcomers.pluck(:person_id)).to eq([ second_person.id ])
  end

  it "counts people who attended a portal facilitator training, and lists their FAs" do
    training = create(:event, facilitator_training: true, start_date: Time.zone.local(2026, 3, 12, 9))
    registration = create(:event_registration, event: training, registrant: first_person, status: "attended")
    create(:event_registration, event: training, registrant: second_person, status: "no_show")
    affiliation = fa(first_person, la_org, Date.new(2026, 3, 12))
    affiliation.update!(event_registration: registration)

    expect(row(2026).trained).to eq(1)
    fa(second_person, other_org, Date.new(2025, 1, 1))
    expect(row(2025).trained).to be_nil
    expect(Affiliation.search_by_params({ kind: "facilitator", trained_year: "2026" })).to eq([ affiliation ])
  end

  it "counts countries outside the US with an active program" do
    abroad = create(:organization)
    create(:address, addressable: abroad, locality: Address::OUTSIDE_USA, state: "Jalisco", country: "Mexico", primary: true)
    fa(first_person, abroad, Date.new(2021, 1, 1))
    fa(second_person, other_org, Date.new(2021, 1, 1))

    expect(row(2021)).to have_attributes(countries: 1, states: 1)
  end

  it "leaves out job, unstarted and zero-length affiliations" do
    create(:affiliation, type: "job", title: "Director", person: first_person, organization: la_org, start_date: Date.new(2021, 1, 1))
    fa(second_person, la_org, Date.new(2021, 5, 1), Date.new(2021, 5, 1))
    fa(first_person, other_org, Date.new(2021, 2, 1))

    expect(row(2021)).to have_attributes(facilitators: 1, programs: 1, la_programs: 0)
  end

  it "sorts programs with an FA started by their program type on that start" do
    fa(first_person, la_org, Date.new(2018, 1, 1), Date.new(2019, 12, 31))
    fa(second_person, la_org, Date.new(2021, 4, 1))
    fa(first_person, other_org, Date.new(2021, 4, 1))

    expect(row(2021).program_types).to eq(new: 1, ongoing: 0, reinstated: 1)
  end

  it "matches the affiliations index filters behind each count" do
    fa(first_person, la_org, Date.new(2020, 3, 1))
    fa(second_person, other_org, Date.new(2021, 1, 1))

    active = Affiliation.search_by_params({ kind: "facilitator", active_year: "2021" })
    la_active = Affiliation.search_by_params({ kind: "facilitator", active_year: "2021", region: "la_county" })
    expect(active.distinct.count(:person_id)).to eq(row(2021).facilitators)
    expect(la_active.distinct.count(:person_id)).to eq(row(2021).la_facilitators)
  end
end
