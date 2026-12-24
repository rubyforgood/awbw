require "rails_helper"

RSpec.describe OrganizationSnapshot do
  subject(:snapshot) { described_class.new(organization) }

  let(:organization) { create(:organization) }
  let(:live_training) { create(:event, facilitator_training: true, on_demand: false) }
  let(:on_demand_training) do
    create(:event, facilitator_training: true, on_demand: true, start_date: 1.month.ago, end_date: 1.month.from_now)
  end

  def facilitator
    create(:person).tap { |person| create(:affiliation, :facilitator, person:, organization:, start_date: 1.year.ago) }
  end

  def train(event, person: create(:person), status: "attended", through: organization)
    create(:event_registration, registrant: person, event:, status:).tap do |registration|
      registration.organizations << through if through
    end
  end

  describe "facilitator counts" do
    it "splits active facilitators by the training they attended, anywhere" do
      both = facilitator
      train(live_training, person: both)
      train(on_demand_training, person: both)
      train(on_demand_training, person: facilitator, through: create(:organization))
      train(live_training, person: facilitator, status: "no_show")

      expect(snapshot.facilitator_count).to eq(3)
      expect(snapshot.live_trained_facilitator_count).to eq(1)
      expect(snapshot.on_demand_trained_facilitator_count).to eq(2)
      expect(snapshot.untrained_facilitator_count).to eq(1)
    end

    it "leaves out former facilitators and events that aren't facilitator trainings" do
      former = create(:person)
      create(:affiliation, :facilitator, person: former, organization:, start_date: 3.years.ago, end_date: 1.year.ago)
      train(live_training, person: former)
      train(create(:event, facilitator_training: false), person: facilitator)

      expect(snapshot.facilitator_count).to eq(1)
      expect(snapshot.live_trained_facilitator_count).to eq(0)
      expect(snapshot.untrained_facilitator_count).to eq(1)
    end
  end

  describe "#ended_facilitator_count" do
    def served(person, **attrs) = create(:affiliation, :facilitator, person:, organization:, **attrs)

    it "counts people whose facilitating here ended, even if they facilitate elsewhere" do
      moved = create(:person)
      2.times { |i| served(moved, start_date: (6 - i * 2).years.ago, end_date: (5 - i * 2).years.ago) }
      create(:affiliation, :facilitator, person: moved, start_date: 1.year.ago)

      expect(snapshot.ended_facilitator_count).to eq(1)
    end

    it "leaves out people who came back, are about to, never served a term, or only held a job" do
      returned, returning, no_show, employee = create_list(:person, 4)
      [ returned, returning ].each { |person| served(person, start_date: 4.years.ago, end_date: 3.years.ago) }
      served(returned, start_date: 1.year.ago)
      served(returning, start_date: 1.month.from_now)
      served(no_show, start_date: 1.year.ago, end_date: 1.year.ago)
      create(:affiliation, person: employee, organization:, title: "Director", start_date: 4.years.ago, end_date: 3.years.ago)

      expect(snapshot.ended_facilitator_count).to eq(0)
    end
  end

  describe "on-demand spots" do
    it "earns 10 per person 2-day trained through the organization, once per person" do
      repeat = create(:person)
      train(live_training, person: repeat)
      train(create(:event, facilitator_training: true), person: repeat)
      train(live_training)
      train(live_training, status: "no_show")
      train(live_training, through: create(:organization))

      expect(snapshot.live_trainee_count).to eq(2)
      expect(snapshot.on_demand_spots_earned).to eq(20)
      expect(snapshot.on_demand_spots_left).to eq(20)
    end

    it "uses one for each person trained or still in progress" do
      train(live_training)
      train(on_demand_training)
      train(on_demand_training, status: "registered")
      train(on_demand_training, status: "cancelled")
      train(on_demand_training, through: nil)

      expect(snapshot.on_demand_completed_count).to eq(1)
      expect(snapshot.on_demand_in_progress_count).to eq(1)
      expect(snapshot.on_demand_spots_left).to eq(8)
    end

    it "releases the spot of someone who hadn't finished when the training ended" do
      ended = create(:event, facilitator_training: true, on_demand: true, start_date: 1.year.ago, end_date: 1.month.ago)
      train(live_training)
      train(ended, status: "registered")

      expect(snapshot.on_demand_in_progress_count).to eq(0)
      expect(snapshot.on_demand_spots_left).to eq(10)
    end

    it "goes negative when more were used than earned" do
      train(on_demand_training)

      expect(snapshot.on_demand_spots_left).to eq(-1)
    end
  end

  describe "membership counts" do
    it "counts the current people's renewing and ending memberships, once per membership" do
      member = facilitator
      create(:affiliation, person: member, organization:, title: "Director", start_date: 1.year.ago)
      create(:membership, person: member)
      create(:membership, :renewal_off, person: facilitator)
      create(:membership, person: facilitator, start_date: 2.years.ago.to_date)
      create(:membership, person: facilitator, start_date: 1.month.from_now.to_date)

      expect(snapshot.renewing_membership_count).to eq(1)
      expect(snapshot.ending_membership_count).to eq(1)
      expect(snapshot.active_membership_count).to eq(2)
    end

    it "counts each lapsed person once, leaving out anyone with a current or upcoming membership" do
      lapsed, renewed, returning = Array.new(3) { facilitator }
      create(:membership, person: lapsed, start_date: 4.years.ago.to_date)
      [ lapsed, renewed, returning ].each { |person| create(:membership, person:, start_date: 2.years.ago.to_date) }
      create(:membership, person: renewed)
      create(:membership, person: returning, start_date: 1.month.from_now.to_date)

      expect(snapshot.ended_membership_count).to eq(1)
    end

    it "leaves out people who have left the organization" do
      former = create(:person)
      create(:affiliation, :facilitator, person: former, organization:, start_date: 3.years.ago, end_date: 1.year.ago)
      create(:membership, person: former)

      expect(snapshot.active_membership_count).to eq(0)
    end
  end

  describe "#primary_contacts" do
    it "lists people on active primary-contact affiliations once" do
      contact = create(:person)
      create(:affiliation, :facilitator, person: contact, organization:, primary_contact: true, start_date: 1.year.ago)
      create(:affiliation, person: contact, organization:, title: "Director", primary_contact: true, start_date: 1.year.ago)
      create(:affiliation, organization:, primary_contact: true, start_date: 3.years.ago, end_date: 1.year.ago)

      expect(snapshot.primary_contacts).to eq([ contact ])
    end
  end
end
