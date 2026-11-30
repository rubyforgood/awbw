module Analytics
  # A registration's change log: the registration itself plus its money ledger —
  # allocations against it or its CE registrations (current ones by id, deleted ones
  # through the record their delete snapshot names) and the discounts behind them.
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
      allocation_ids = live_allocation_ids | deleted_allocation_ids
      Ahoy::Event.where(resource_type: "EventRegistration", resource_id: @registration.id)
        .or(Ahoy::Event.where(resource_type: "Allocation", resource_id: allocation_ids))
        .or(Ahoy::Event.where(resource_type: "Discount", resource_id: self.class.discount_ids(allocation_ids)))
    end

    private

    def ce_registration_ids
      @ce_registration_ids ||= @registration.continuing_education_registrations.ids
    end

    def live_allocation_ids
      Allocation.where(allocatable_type: "EventRegistration", allocatable_id: @registration.id)
        .or(Allocation.where(allocatable_type: "ContinuingEducationRegistration", allocatable_id: ce_registration_ids))
        .ids
    end

    def deleted_allocation_ids
      owners = { "EventRegistration" => [ @registration.id ], "ContinuingEducationRegistration" => ce_registration_ids }
      conditions = owners.reject { |_type, ids| ids.empty? }.map { |type, ids| allocatable_snapshot(type, ids) }
      Ahoy::Event.where(resource_type: "Allocation", name: "destroy.allocation")
        .where(conditions.join(" OR "))
        .distinct.pluck(:resource_id)
    end

    def allocatable_snapshot(type, ids)
      Ahoy::Event.sanitize_sql_array([
        "(JSON_UNQUOTE(JSON_EXTRACT(ahoy_events.properties, '$.attributes.allocatable_type')) = ? AND " \
        "CAST(JSON_EXTRACT(ahoy_events.properties, '$.attributes.allocatable_id') AS UNSIGNED) IN (?))",
        type, ids
      ])
    end
  end
end
