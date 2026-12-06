require "rails_helper"

RSpec.describe TransferChains do
  let(:person) { create(:person) }
  let!(:a) { create(:event_registration, registrant: person, status: "transferred_out") }
  let!(:b) { create(:event_registration, registrant: person, status: "transferred_out", transferred_from_registration: a) }
  let!(:c) { create(:event_registration, registrant: person, transferred_from_registration: b) }

  it "loads the whole chain from any stop" do
    expect(described_class.new([ b.id ]).ids).to contain_exactly(a.id, b.id, c.id)
  end

  it "lists earlier and later stops, nearest first" do
    chains = described_class.new([ b.id ])

    expect(chains.earlier_stop_ids(c.id)).to eq([ b.id, a.id ])
    expect(chains.later_stop_ids(a.id)).to eq([ b.id, c.id ])
    expect(chains.later_stop_ids(c.id)).to be_empty
  end

  it "carries each stop's status and event" do
    expect(described_class.new([ a.id ]).stop(b.id)).to have_attributes(status: "transferred_out", event_id: b.event_id)
  end

  it "bills each transferred-out stop at the latest one, and an active stop at itself" do
    chains = described_class.new([ a.id ])

    expect(chains.billing_id(a.id)).to eq(c.id)
    expect(chains.billing_id(b.id)).to eq(c.id)
    expect(chains.billing_id(c.id)).to eq(c.id)
  end

  it "bills a stop sent back at the registration it went back to" do
    origin = create(:event_registration, registrant: person)
    sent_back = create(:event_registration, registrant: person, status: "transferred_out", returned_to_registration: origin)

    expect(described_class.new([ sent_back.id ]).billing_id(sent_back.id)).to eq(origin.id)
  end

  it "walks chains across a filtered relation's scope" do
    earlier = EventRegistration.where(id: c.id).scoping { described_class.new([ c.id ]).earlier_stop_ids(c.id) }

    expect(earlier).to eq([ b.id, a.id ])
  end
end
