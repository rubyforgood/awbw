require "set"

module PersonServices
  # Surfaces likely-duplicate people for the deduper's candidate list. Clusters
  # people by several signals — nickname/legal-name-aware name match, shared
  # email (email or email_2), FileMaker code, and date of birth plus last name —
  # then annotates each cluster with why it was flagged. Two records grouped by
  # name but carrying different FileMaker codes are surfaced as a caution for an
  # admin to verify, never silently treated as a clean merge.
  class DuplicateFinder
    Group = Struct.new(:key, :label, :records, :matches, :reasons, :tier, keyword_init: true)

    MATCH_FILTERS = {
      "name" => "Same name",
      "name_variant" => "Nickname or legal name",
      "email" => "Shared email",
      "date_of_birth" => "Same date of birth",
      "filemaker_code" => "Same FileMaker code",
      "different_filemaker_codes" => "Different FileMaker codes"
    }.freeze

    MATCH_COLUMNS = %i[id first_name legal_first_name last_name email email_2 filemaker_code date_of_birth].freeze

    # Just the matched columns of every person — full records (and their logins) load only for grouped people.
    Candidate = Struct.new(*MATCH_COLUMNS) do
      def filemaker_codes = Person.split_filemaker_codes(filemaker_code)
    end

    def initialize(scope = Person.all)
      @scope = scope
      @people = scope.pluck(*MATCH_COLUMNS).map { |values| Candidate.new(*values) }
    end

    def groups
      by_id = @scope.where(id: components.flatten).includes(:user).index_by(&:id)
      components.filter_map do |ids|
        records = ids.sort.filter_map { |id| by_id[id] }
        next if records.size < 2

        reasons = reasons_for(records)
        Group.new(
          key: records.map(&:id).join("-"),
          label: records.first.full_name.to_s,
          records: records,
          matches: reasons.keys,
          reasons: reasons.values
        )
      end.sort_by { |group| group.label.to_s.downcase }
    end

    def group_count = components.size

    private

    def components
      @components ||= begin
        union = UnionFind.new(@people.map(&:id), apart: NotDuplicatePair.id_pairs_for(Person))
        cluster(union) { |person| name_keys(person) }
        cluster(union) { |person| email_keys(person) }
        cluster(union) { |person| Array(filemaker_key(person)) }
        cluster(union) { |person| Array(dob_key(person)) }
        union.components.select { |ids| ids.size > 1 }
      end
    end

    def cluster(union)
      buckets = Hash.new { |hash, key| hash[key] = [] }
      @people.each do |person|
        yield(person).each { |key| buckets[key] << person.id }
      end
      buckets.each_value { |ids| union.union_all(ids) if ids.size > 1 }
    end

    # Each way the records matched, as { MATCH_FILTERS key => text shown on the card }.
    def reasons_for(records)
      reasons = {}
      exact = records.map { |person| exact_name_key(person) }.uniq
      if exact.size == 1
        reasons["name"] = "Same name"
      elsif shared?(records) { |person| name_keys(person) }
        reasons["name_variant"] = "Same name (nickname or legal-name variant)"
      end

      reasons["email"] = "Shared email" if shared?(records) { |person| email_keys(person) }
      reasons["date_of_birth"] = "Same date of birth" if shared?(records) { |person| Array(dob_key(person)) }
      reasons.merge(filemaker_reasons(records))
    end

    def filemaker_reasons(records)
      code_sets = records.map(&:filemaker_codes).reject(&:empty?)
      return {} if code_sets.size < 2

      codes = code_sets.flatten.uniq.sort
      shared = codes.select { |code| code_sets.count { |set| set.include?(code) } > 1 }
      return { "filemaker_code" => "Same FileMaker code (#{shared.join(", ")})" } if shared.any?

      { "different_filemaker_codes" => "⚠ Different FileMaker codes (#{codes.join(", ")}) — verify these are the same person" }
    end

    def shared?(records)
      keys = records.flat_map { |person| Array(yield(person)) }
      keys.tally.any? { |_key, count| count > 1 }
    end

    # First-name variant (nickname or legal first name) paired with the last name,
    # so "Bob Smith" and "Robert Smith" share a key and cluster together.
    def name_keys(person)
      last = normalized(person.last_name)
      return [] if last.blank?

      first_forms = [ person.first_name, person.legal_first_name ].filter_map { |name| name.presence }
      first_forms.flat_map { |name| NicknameMap.variants_for(name) }.uniq.map { |variant| "#{variant}|#{last}" }
    end

    def exact_name_key(person)
      "#{NicknameMap.normalize(person.first_name)}|#{normalized(person.last_name)}"
    end

    def email_keys(person)
      [ person.email, person.email_2 ].filter_map { |email| email.to_s.strip.downcase.presence }
    end

    def filemaker_key(person)
      person.filemaker_codes.map { |code| "fm|#{code.downcase}" }
    end

    def dob_key(person)
      last = normalized(person.last_name)
      "dob|#{person.date_of_birth}|#{last}" if person.date_of_birth && last.present?
    end

    def normalized(value)
      NicknameMap.normalize(value)
    end
  end
end
