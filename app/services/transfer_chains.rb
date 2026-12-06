# The transfer chains a set of registrations belong to, loaded in bulk (one query per
# hop): every registration each was transferred from and into. A chain keeps every
# stop, so A → B → C is three registrations linked by transferred_from_registration_id.
class TransferChains
  Stop = Data.define(:id, :from_id, :status, :event_id, :returned_to_id)

  def initialize(registration_ids)
    @registration_ids = registration_ids.to_a.uniq
  end

  def stop(id) = stops[id]

  # Every registration on the loaded chains, the given ones included.
  def ids = stops.keys

  # The registrations this one was transferred from, nearest first.
  def earlier_stop_ids(id)
    walk(id) { |current| stops[current]&.from_id }
  end

  # The registrations this one was transferred into, nearest first.
  def later_stop_ids(id)
    walk(id) { |current| next_stop_by_id[current] }
  end

  # The registration whose balance this one settles, matching EventRegistration#billing_registration:
  # a transferred-out reg follows where the registrant went next, to the end.
  def billing_id(id)
    walk(id) do |current|
      stop = stops[current]
      next unless stop&.status == "transferred_out"

      next_stop_by_id[current] || stop.returned_to_id
    end.last || id
  end

  private

  def walk(id)
    ids = []
    while (id = yield(id)) && !ids.include?(id)
      ids << id
    end
    ids
  end

  def next_stop_by_id
    @next_stop_by_id ||= stops.values.select(&:from_id).to_h { |stop| [ stop.from_id, stop.id ] }
  end

  # Unscoped so a chain walked from inside a filtered relation still crosses events.
  def stops
    @stops ||= {}.tap do |map|
      expanded = Set.new
      frontier = @registration_ids
      while frontier.any?
        expanded.merge(frontier)
        EventRegistration.unscoped
          .where(id: frontier).or(EventRegistration.unscoped.where(transferred_from_registration_id: frontier))
          .pluck(:id, :transferred_from_registration_id, :status, :event_id, :returned_to_registration_id)
          .each { |id, from_id, status, event_id, returned_to_id| map[id] ||= Stop.new(id:, from_id:, status:, event_id:, returned_to_id:) }
        frontier = map.values.flat_map { |stop| [ stop.id, stop.from_id, stop.returned_to_id ] }.compact.uniq.reject { |id| expanded.include?(id) }
      end
    end
  end
end
