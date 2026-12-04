require "rails_helper"

RSpec.describe Analytics::ActivityTimeline do
  describe "#entries" do
    it "merges events and communications into one timeline, newest first" do
      older_event = build_stubbed(:ahoy_event, time: 3.days.ago)
      newer_event = build_stubbed(:ahoy_event, time: 1.hour.ago)
      middle_comm = build_stubbed(:notification, created_at: 1.day.ago)

      entries = described_class.new(
        events: [ older_event, newer_event ],
        communications: [ middle_comm ]
      ).entries

      expect(entries.map(&:record)).to eq([ newer_event, middle_comm, older_event ])
    end

    it "tags each entry with its kind" do
      event = build_stubbed(:ahoy_event, time: 1.hour.ago)
      comm = build_stubbed(:notification, created_at: 2.hours.ago)

      entries = described_class.new(events: [ event ], communications: [ comm ]).entries

      expect(entries.find(&:communication?).record).to eq(comm)
      expect(entries.reject(&:communication?).map(&:record)).to eq([ event ])
    end

    it "uses event#time and notification#created_at as the sort key" do
      event = build_stubbed(:ahoy_event, time: 5.minutes.ago)
      comm = build_stubbed(:notification, created_at: 10.minutes.ago)

      entries = described_class.new(events: [ event ], communications: [ comm ]).entries

      expect(entries.map(&:occurred_at)).to eq([ event.time, comm.created_at ])
    end

    it "sorts oldest first when asked" do
      older_event = build_stubbed(:ahoy_event, time: 3.days.ago)
      newer_comm = build_stubbed(:notification, created_at: 1.day.ago)

      entries = described_class.new(events: [ older_event ], communications: [ newer_comm ], direction: "asc").entries

      expect(entries.map(&:record)).to eq([ older_event, newer_comm ])
    end

    it "sorts by activity name across both streams" do
      update_event = build_stubbed(:ahoy_event, name: "update.person", time: 1.hour.ago)
      create_event = build_stubbed(:ahoy_event, name: "create.comment", time: 2.hours.ago)
      comm = build_stubbed(:notification, direction: "outgoing", created_at: 3.hours.ago)

      entries = described_class.new(events: [ update_event, create_event ], communications: [ comm ],
                                     sort: "name", direction: "asc").entries

      expect(entries.map(&:record)).to eq([ comm, create_event, update_event ])
    end

    it "sorts by user name across both streams" do
      zed_event = build_stubbed(:ahoy_event, user: build_stubbed(:user, first_name: "Zed", last_name: "Last"), time: 1.hour.ago)
      guest_event = build_stubbed(:ahoy_event, user: nil, time: 2.hours.ago)
      amy_comm = build_stubbed(:notification, sender: build_stubbed(:user, first_name: "Amy", last_name: "First"),
                                              created_at: 3.hours.ago)

      entries = described_class.new(events: [ zed_event, guest_event ], communications: [ amy_comm ],
                                     sort: "user", direction: "desc").entries

      expect(entries.map(&:record)).to eq([ zed_event, amy_comm, guest_event ])
    end

    it "handles empty streams" do
      expect(described_class.new(events: [], communications: []).entries).to eq([])
    end
  end
end
