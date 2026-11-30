module Analytics
  # A registration's change log: the registration itself plus its money ledger —
  # allocations against it (current ones by id, deleted ones through the
  # registration their delete snapshot names) and the discounts behind them.
  class RegistrationActivityEvents
    ALLOCATION_LOG = %w[ create.allocation destroy.allocation ].freeze

    # Discount ids behind these allocations. A discount names no registration or
    # person, so it's reached through the allocations that applied it — read from
    # their create/destroy snapshots too, so a deleted discount is still found.
    def self.discount_ids(allocation_ids)
      live = Allocation.where(id: allocation_ids, source_type: "Discount").pluck(:source_id)
      logged = Ahoy::Event.where(resource_type: "Allocation", resource_id: allocation_ids, name: ALLOCATION_LOG)
        .where("JSON_UNQUOTE(JSON_EXTRACT(ahoy_events.properties, '$.attributes.source_type')) = 'Discount'")
        .pluck(Arel.sql("CAST(JSON_EXTRACT(ahoy_events.properties, '$.attributes.source_id') AS UNSIGNED)"))
      (live | logged).compact
    end

    def initialize(registration)
      @registration = registration
    end

    def change_log
      allocation_ids = @registration.allocations.ids | deleted_allocation_ids
      Ahoy::Event.where(resource_type: "EventRegistration", resource_id: @registration.id)
        .or(Ahoy::Event.where(resource_type: "Allocation", resource_id: allocation_ids))
        .or(Ahoy::Event.where(resource_type: "Discount", resource_id: self.class.discount_ids(allocation_ids)))
    end

    private

    def deleted_allocation_ids
      Ahoy::Event.where(resource_type: "Allocation", name: "destroy.allocation")
        .where("JSON_UNQUOTE(JSON_EXTRACT(ahoy_events.properties, '$.attributes.allocatable_type')) = 'EventRegistration'")
        .where("CAST(JSON_EXTRACT(ahoy_events.properties, '$.attributes.allocatable_id') AS UNSIGNED) = ?", @registration.id)
        .distinct.pluck(:resource_id)
    end
  end
end
