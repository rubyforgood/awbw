module PersonServices
  # Fills a blank middle name from the FileMaker Rolodex rows a person's codes point to.
  # A person whose rows name different middle names, who already holds a different one,
  # whose row holds a nickname (FmRolodex.nickname?), or whose FileMaker middle name is
  # already their first name, other first name, or pronunciation is reported and left as is.
  # A dry run reports what it would write.
  class ImportFmMiddleNames
    OUTCOMES = %i[filled already_set kept conflicting nickname other_name_field].freeze
    SAMPLE_SIZE = 20

    attr_reader :results

    def initialize(dry_run: true)
      @dry_run = dry_run
      @results = OUTCOMES.index_with { { count: 0, sample: [] } }
    end

    def call
      @middle_names = archive_middle_names
      Person.with_code_in_archive(FmRolodex).find_each { |person| import(person) }
      track unless @dry_run
      self
    end

    private

    def archive_middle_names
      FmRolodex.where("JSON_TYPE(JSON_EXTRACT(data, '$.MiddleName')) = 'STRING'")
               .pluck(:fm_id, Arel.sql("JSON_UNQUOTE(JSON_EXTRACT(data, '$.MiddleName'))"))
               .to_h { |fm_id, name| [ fm_id, Person.normalize_name(name) ] }
               .select { |_fm_id, name| name.match?(/\p{L}/) }
    end

    def import(person)
      names = person.filemaker_codes.filter_map { |code| @middle_names[code] }.uniq(&:downcase)
      return if names.empty?

      label = "##{person.id} #{person.full_name} (#{person.filemaker_code})"
      nicknames, names = names.partition { |name| FmRolodex.nickname?(name) }
      return record(:nickname, "#{label}: FileMaker has #{quoted(nicknames)}") if names.empty?

      held, names = names.partition { |name| held_elsewhere?(person, name) }
      return record(:other_name_field, "#{label}: FileMaker's #{quoted(held)} is already their first name, other first name, or pronunciation") if names.empty?
      return record(:conflicting, "#{label}: FileMaker has #{quoted(names)}") if names.many?

      name = names.sole
      return record(:already_set, label) if person.middle_name.to_s.casecmp?(name)
      return record(:kept, "#{label}: kept “#{person.middle_name}”, FileMaker has “#{name}”") if person.middle_name.present?

      person.update_columns(middle_name: name.truncate(255)) unless @dry_run
      record(:filled, "#{label} → “#{name}”")
    end

    def held_elsewhere?(person, name)
      [ person.first_name, person.legal_first_name, person.pronunciation ].any? { |held| held.to_s.squish.casecmp?(name) }
    end

    def quoted(names)
      names.map { |name| "“#{name}”" }.to_sentence
    end

    def record(outcome, line)
      @results[outcome][:count] += 1
      @results[outcome][:sample] << line if outcome != :filled || @results[outcome][:sample].size < SAMPLE_SIZE
    end

    def track
      Ahoy::Tracker.new.track("backfill.person_middle_name", OUTCOMES.index_with { |outcome| @results[outcome][:count] })
    end
  end
end
