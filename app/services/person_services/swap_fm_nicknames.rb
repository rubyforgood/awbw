module PersonServices
  # FileMaker staff typed the name someone goes by into MiddleName — "(Patty)" — with
  # their legal first name in FirstName. The portal's first name is the preferred one
  # and "Other first name" (legal_first_name) the legal one, so this puts the nickname
  # in first_name and FileMaker's FirstName in legal_first_name, parens and quotes
  # stripped. Only people whose names still match what FileMaker gave them change;
  # everyone else is reported. A dry run reports what it would write.
  #
  # The actor (a User) is stamped as each changed person's updater and on the summary event.
  #
  # Per-row exceptions, each a list of FmRolodex IDs:
  #   skip:          leave the person as is
  #   pronunciation: the bracketed value is how to say the first name
  #   other_name:    the bracketed value is the formal name; the first name stays
  class SwapFmNicknames
    Change = Data.define(:person, :fm_id, :fm_first_name, :fm_middle_name, :outcome, :attributes, :reason, :before) do
      def after
        before.merge(attributes.transform_keys(&:to_s))
      end
    end
    NAME_FIELDS = %w[first_name legal_first_name middle_name last_name pronunciation].freeze

    OUTCOMES = {
      swap: "Swap: nickname becomes first name, FileMaker first name becomes other first name",
      fill_other_name: "Fill other first name: first name is already the nickname",
      pronunciation: "Fill first name pronunciation",
      other_name: "Fill other first name with the bracketed formal name",
      unchanged: "Nothing to do",
      skipped: "Not applied"
    }.freeze

    attr_reader :changes

    def initialize(dry_run: true, actor: nil, skip: [], pronunciation: [], other_name: [])
      @dry_run = dry_run
      @actor = actor
      @skip = skip.to_set
      @pronunciation = pronunciation.to_set
      @other_name = other_name.to_set
      @changes = []
      @planned = Set.new
    end

    def call
      rows = nickname_rows
      Person.with_any_filemaker_code(rows.keys).find_each do |person|
        person.filemaker_codes.filter_map { |code| rows[code] }.each { |rolodex| plan(person, rolodex) }
      end
      apply unless @dry_run
      self
    end

    def counts
      OUTCOMES.keys.index_with { |outcome| @changes.count { |change| change.outcome == outcome } }
    end

    def self.strip(value)
      value.to_s.delete("()\"").squish
    end

    private

    def nickname_rows
      FmRolodex.where("JSON_UNQUOTE(JSON_EXTRACT(data, '$.MiddleName')) REGEXP '[()\"]'")
               .index_by(&:fm_id)
    end

    # A person reached by two rows carrying the same nickname changes once.
    def plan(person, rolodex)
      return if @planned.include?(person.id)

      nickname = self.class.strip(rolodex.data["MiddleName"])
      fm_first = Person.normalize_name(rolodex.data["FirstName"]).to_s
      outcome, attributes, reason = decide(person, rolodex.fm_id, nickname, fm_first)
      @planned << person.id if attributes.any?
      @changes << Change.new(person:, fm_id: rolodex.fm_id, fm_first_name: fm_first,
                             fm_middle_name: rolodex.data["MiddleName"], outcome:, attributes:, reason:,
                             before: person.attributes.slice(*NAME_FIELDS))
    end

    def decide(person, fm_id, nickname, fm_first)
      return [ :skipped, {}, "on the skip list" ] if @skip.include?(fm_id)
      return [ :skipped, {}, "no nickname left once brackets are stripped" ] if nickname.blank?
      return pronunciation(person, nickname) if @pronunciation.include?(fm_id)
      return other_name(person, nickname) if @other_name.include?(fm_id)

      first = person.first_name
      legal = person.legal_first_name
      if same?(first, nickname)
        return [ :unchanged, {}, nil ] if legal.present? || same?(fm_first, nickname)

        return [ :fill_other_name, { legal_first_name: fm_first }, nil ]
      end
      return [ :swap, { first_name: nickname, legal_first_name: fm_first }, nil ] if same?(first, fm_first) && (legal.blank? || same?(legal, nickname))

      [ :skipped, {}, "first name changed since FileMaker" ]
    end

    def pronunciation(person, nickname)
      return [ :skipped, {}, "already has a pronunciation" ] if person.pronunciation.present?

      [ :pronunciation, { pronunciation: nickname }, nil ]
    end

    def other_name(person, nickname)
      return [ :skipped, {}, "already has an other first name" ] if person.legal_first_name.present?

      [ :other_name, { legal_first_name: nickname }, nil ]
    end

    def same?(left, right)
      left.to_s.squish.casecmp?(right.to_s.squish)
    end

    # Validated like any edit (a locked or duplicate name fails and is reported), then
    # written without callbacks so the run logs one summary event, not one per person.
    def apply
      @changes.map! do |change|
        next change if change.attributes.empty?

        person = change.person
        person.assign_attributes(change.attributes)
        if person.valid?
          person.update_columns(change.attributes.to_h { |attribute, _| [ attribute, person[attribute] ] }.merge(stamps))
          change
        else
          person.restore_attributes
          change.with(outcome: :skipped, reason: person.errors.full_messages.to_sentence)
        end
      end
      Ahoy::Tracker.new(user: @actor).track("backfill.person_fm_nickname_swap", counts)
    end

    def stamps
      @actor ? { updated_by_id: @actor.id, updated_at: Time.current } : {}
    end
  end
end
