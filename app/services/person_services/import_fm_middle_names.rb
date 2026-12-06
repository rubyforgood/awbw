module PersonServices
  # Fills a blank middle name from the FileMaker Rolodex rows a person's codes point to,
  # a bare initial given its period. A person whose rows name different middle names,
  # who already holds a different one, whose row holds a nickname ("(Liz)"),
  # whose FileMaker middle name is already their first name, other first name,
  # pronunciation, or part of their last name, or whose row is on the skip list (FmRolodex
  # IDs) is reported and left as is. A dry run reports what it would write.
  #
  # Each fill saves as an edit by the actor (a User): they're stamped as the updater and
  # credited on every person's update.person activity entry and the summary event.
  class ImportFmMiddleNames
    OUTCOMES = {
      filled: "Filled",
      already_set: "Already set",
      kept: "Not applied — person already has a different middle name",
      conflicting: "Not applied — FileMaker rows disagree",
      nickname: "Not applied — FileMaker holds a nickname, not a middle name",
      other_name_field: "Not applied — already their first name, other first name, or pronunciation",
      in_last_name: "Not applied — already part of their last name",
      skipped: "Not applied — on the skip list",
      failed: "Not applied — the person didn't save"
    }.freeze
    SOURCE = "import_fm_middle_names".freeze
    NICKNAME_MARKS = /[()"“”]/
    # Single quotes or backticks mark a nickname only as a pair around the whole value ('Liz');
    # a lone one is an okina or apostrophe that belongs to the name (Ka`iulani, O'Neil).
    WRAPPED_NICKNAME = /\A\s*[`'‘].+[`'’]\s*\z/

    attr_reader :results

    def initialize(dry_run: true, actor: nil, skip: [])
      @dry_run = dry_run
      @actor = actor
      @skip = skip.to_set
      @results = OUTCOMES.keys.index_with { { count: 0, lines: [] } }
    end

    def call
      @middle_names = archive_middle_names
      Current.set(user: @actor, source: SOURCE) do
        Person.with_code_in_archive(FmRolodex).find_each { |person| import(person) }
        Analytics::LifecycleBuffer.flush_to(tracker) unless @dry_run
      end
      tracker.track("backfill.person_middle_name", OUTCOMES.keys.index_with { |outcome| @results[outcome][:count] }) unless @dry_run
      self
    end

    private

    def tracker
      @tracker ||= Ahoy::Tracker.new(user: @actor)
    end

    def archive_middle_names
      FmRolodex.where("JSON_TYPE(JSON_EXTRACT(data, '$.MiddleName')) = 'STRING'")
               .pluck(:fm_id, Arel.sql("JSON_UNQUOTE(JSON_EXTRACT(data, '$.MiddleName'))"))
               .to_h { |fm_id, name| [ fm_id, tidy(name) ] }
               .select { |_fm_id, name| name.match?(/\p{L}/) }
    end

    def import(person)
      codes = person.filemaker_codes.select { |code| @middle_names.key?(code) }
      return if codes.empty?

      label = "##{person.id} #{person.full_name} (#{person.filemaker_code})"
      return record(:skipped, label) if codes.any? { |code| @skip.include?(code) }

      names = codes.map { |code| @middle_names[code] }.uniq(&:downcase)
      nicknames, names = names.partition { |name| nickname?(name) }
      return record(:nickname, "#{label}: FileMaker has #{quoted(nicknames)}") if names.empty?

      held, names = names.partition { |name| held_elsewhere?(person, name) }
      return record(:other_name_field, "#{label}: FileMaker's #{quoted(held)} is already their first name, other first name, or pronunciation") if names.empty?

      in_last, names = names.partition { |name| in_last_name?(person, name) }
      return record(:in_last_name, "#{label}: FileMaker's #{quoted(in_last)} is already in “#{person.last_name}”") if names.empty?
      return record(:conflicting, "#{label}: FileMaker has #{quoted(names)}") if names.many?

      fill(person, names.sole, label)
    end

    def fill(person, name, label)
      return record(:already_set, label) if person.middle_name.to_s.casecmp?(name)
      return record(:kept, "#{label}: kept “#{person.middle_name}”, FileMaker has “#{name}”") if person.middle_name.present?
      return record(:filled, "#{label} → “#{name}”") if @dry_run
      return record(:filled, "#{label} → “#{name}”") if person.update(middle_name: name.truncate(255))

      record(:failed, "#{label}: #{person.errors.full_messages.to_sentence}")
    end

    # A bare initial ("A") reads as one with its period ("A."), as most of the archive writes it.
    def tidy(name)
      name = Person.normalize_name(name)
      name&.match?(/\A\p{L}\z/) ? "#{name}." : name
    end

    def nickname?(name)
      name.match?(NICKNAME_MARKS) || name.match?(WRAPPED_NICKNAME)
    end

    def held_elsewhere?(person, name)
      [ person.first_name, person.legal_first_name, person.pronunciation ].any? { |held| held.to_s.squish.casecmp?(name) }
    end

    def in_last_name?(person, name)
      " #{person.last_name.to_s.squish.downcase} ".include?(" #{name.squish.downcase} ")
    end

    def quoted(names)
      names.map { |name| "“#{name}”" }.to_sentence
    end

    def record(outcome, line)
      @results[outcome][:count] += 1
      @results[outcome][:lines] << line
    end
  end
end
