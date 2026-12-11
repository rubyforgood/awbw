require "set"

module EventRegistrationServices
  # Surfaces likely-duplicate registrations for the deduper's candidate list. The
  # (registrant_id, event_id) unique index already forbids one person registering
  # for the same event twice, so a duplicate is one real person registered for the
  # same event under two different Person records. Clusters registrations for the
  # same event whose registrants share a signal — nickname/legal-name-aware name,
  # email (or email_2), or FileMaker code — then annotates each cluster with why it
  # was flagged. Registrants grouped by name but carrying different FileMaker codes
  # are surfaced as a caution to verify, never silently treated as a clean merge.
  class DuplicateFinder
    Group = Struct.new(:key, :label, :records, :reasons, :tier, keyword_init: true)

    # The registration and registrant columns the signals compare, read for every
    # registration — full records load only for grouped registrations.
    MATCH_COLUMNS = {
      id: "event_registrations.id", event_id: "event_registrations.event_id",
      first_name: "people.first_name", legal_first_name: "people.legal_first_name", last_name: "people.last_name",
      email: "people.email", email_2: "people.email_2", filemaker_code: "people.filemaker_code"
    }.freeze

    Candidate = Struct.new(*MATCH_COLUMNS.keys)

    def initialize(scope = EventRegistration.all)
      @scope = scope
      @registrations = scope.joins(:registrant).pluck(*MATCH_COLUMNS.values.map { |column| Arel.sql(column) })
                            .map { |values| Candidate.new(*values) }
    end

    def groups
      candidates = @registrations.index_by(&:id)
      by_id = @scope.where(id: components.flatten).includes({ registrant: :user }, :event).index_by(&:id)
      components.filter_map do |ids|
        records = ids.sort.filter_map { |id| by_id[id] }
        next if records.size < 2

        Group.new(
          key: records.map(&:id).join("-"),
          label: label_for(records),
          records: records,
          reasons: reasons_for(records.map { |record| candidates[record.id] })
        )
      end.sort_by { |group| group.label.to_s.downcase }
    end

    def group_count = components.size

    private

    def components
      @components ||= begin
        union = UnionFind.new(@registrations.map(&:id), apart: NotDuplicatePair.id_pairs_for(EventRegistration))
        cluster(union) { |registration| name_keys(registration) }
        cluster(union) { |registration| email_keys(registration) }
        cluster(union) { |registration| Array(filemaker_key(registration)) }
        union.components.select { |ids| ids.size > 1 }
      end
    end

    def cluster(union)
      buckets = Hash.new { |hash, key| hash[key] = [] }
      @registrations.each do |registration|
        yield(registration).each { |key| buckets[key] << registration.id }
      end
      buckets.each_value { |ids| union.union_all(ids) if ids.size > 1 }
    end

    def label_for(records)
      registrant = records.first.registrant
      "#{registrant&.full_name} — #{records.first.event&.title}"
    end

    def reasons_for(records)
      reasons = []
      reasons << "Same registrant name" if shared?(records) { |registration| name_keys(registration) }
      reasons << "Shared registrant email" if shared?(records) { |registration| email_keys(registration) }
      reasons.concat(filemaker_reasons(records))
      reasons
    end

    def filemaker_reasons(records)
      codes = records.filter_map { |registration| registration.filemaker_code.presence }.uniq.sort
      return [] if codes.empty?
      return [ "⚠ Different FileMaker codes (#{codes.join(", ")}) — verify these are the same person" ] if codes.size > 1

      [ "Same registrant FileMaker code (#{codes.first})" ]
    end

    def shared?(records)
      keys = records.flat_map { |registration| Array(yield(registration)) }
      keys.tally.any? { |_key, count| count > 1 }
    end

    # Only registrations for the same event can be duplicates, so every signal is
    # scoped by event_id — the same person on two different events is legitimate.
    # First-name variant (nickname or legal first name) paired with the last name,
    # so "Bob Smith" and "Robert Smith" on one event cluster together.
    def name_keys(registration)
      last = normalized(registration.last_name)
      return [] if last.blank?

      first_forms = [ registration.first_name, registration.legal_first_name ].filter_map { |name| name.presence }
      first_forms
        .flat_map { |name| NicknameMap.variants_for(name) }
        .uniq
        .map { |variant| "#{registration.event_id}|#{variant}|#{last}" }
    end

    def email_keys(registration)
      [ registration.email, registration.email_2 ]
        .filter_map { |email| email.to_s.strip.downcase.presence }
        .map { |email| "#{registration.event_id}|#{email}" }
    end

    def filemaker_key(registration)
      code = registration.filemaker_code.to_s.strip.downcase
      "#{registration.event_id}|fm|#{code}" if code.present?
    end

    def normalized(value)
      NicknameMap.normalize(value)
    end
  end
end
