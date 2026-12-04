module Analytics
  # Merges a person's or org's Ahoy events and communications into one
  # timeline, sorted like the activity table's columns. They live in separate
  # tables, so the merge and sort happen in Ruby — fine for a bounded, admin-only
  # history.
  class ActivityTimeline
    SORTS = %w[time name user].freeze

    Entry = Data.define(:kind, :record, :occurred_at) do
      def communication? = kind == :communication

      def activity_name
        communication? ? record.timeline_activity_name : record.name.to_s
      end

      # A communication sorts under the staff member who sent it, as an event does
      # under the user who acted.
      def user_name
        user = communication? ? record.sender : record.user
        user&.full_name.to_s.downcase
      end
    end

    def initialize(events:, communications:, sort: "time", direction: "desc")
      @events = events
      @communications = communications
      @sort = SORTS.include?(sort) ? sort : "time"
      @direction = direction == "asc" ? "asc" : "desc"
    end

    def entries
      @entries ||= begin
        sorted = (event_entries + communication_entries).sort_by { |entry| sort_key(entry) }
        @direction == "asc" ? sorted : sorted.reverse
      end
    end

    private

    def sort_key(entry)
      case @sort
      when "name" then [ entry.activity_name, entry.occurred_at ]
      when "user" then [ entry.user_name, entry.occurred_at ]
      else entry.occurred_at
      end
    end

    def event_entries
      @events.map { |event| Entry.new(kind: :event, record: event, occurred_at: event.time) }
    end

    def communication_entries
      @communications.map { |notification| Entry.new(kind: :communication, record: notification, occurred_at: notification.created_at) }
    end
  end
end
