module AffiliationServices
  # What ADR-0011's import layers share (ImportPersonnel, ImportPeopleToOrgs). Each FileMaker row
  # becomes an affiliation, in batches that commit on their own. An exact twin (same person, org,
  # kind, title, dates and status), which Affiliation won't save twice, takes the row's code
  # instead. A row naming a person the portal can't place is skipped with its reason.
  #
  # Activity: runs with no Current.source, so its saves log nothing, then writes one create event
  # per new affiliation, dated when FileMaker entered the row, credited to who entered it, and
  # tagged with the run so UndoImportPersonnel can take one run back.
  module ArchiveRowImport
    include BatchTransaction

    OUTCOMES = %i[created merged already_imported skipped failed].freeze
    BATCH_SIZE = 500

    attr_reader :results, :skip_reasons

    def unmatched_staff = @staff.unmatched

    def initialize(run: nil, progress: nil, dry_run: false)
      @run = run
      @dry_run = dry_run
      @progress = progress
      @results = OUTCOMES.index_with { [] }
      @skip_reasons = Hash.new(0)
      @created = {}
      @trackers = {}
    end

    def call
      load_indexes
      read = 0
      Current.set(source: nil, user: nil) do
        archive.order(:fm_id).find_in_batches(batch_size: BATCH_SIZE) do |rows|
          in_batch_transaction do
            ActiveRecord::Base.no_touching { rows.each { |row| import_row(row) } }
            log_creations
          end
          read += rows.size
          @progress&.call(read)
        end
      end
      self
    end

    private

    def load_people
      @people = FilemakerCodeIndex.new(Person)
      @imported = FilemakerCodeIndex.new(Affiliation)
      @agency_cards = FmRolodex.agency_cards.pluck(:fm_id).to_set
      @rolodex_cards = FmRolodex.pluck(:fm_id).to_set
      @staff = StaffTranslation.new
      @import_user_id = Setting.import_user&.id
    end

    def person_id(row)
      ids = @people.ids(row.data["PersonID"].to_s)
      ids.first if ids.one?
    end

    def person_question(code)
      return [ "names no person" ] if code.blank?
      return [ "names an agency card, not a person", code ] if @agency_cards.include?(code)
      return [ "no Rolodex card for the person in the FileMaker archive", code ] unless @rolodex_cards.include?(code)

      [ @people.ids(code).empty? ? "person wasn't imported" : "person code is on several people", code ]
    end

    def save_new(affiliation, row, label)
      return join_twin(affiliation, row, label) if !affiliation.save && affiliation.errors.empty?
      return failed(affiliation, label) if affiliation.new_record?

      note(affiliation, row)
      @imported.add(row.fm_id, affiliation.id)
      @created[affiliation.id] = affiliation
      record(:created, "#{label} → affiliation ##{affiliation.id}")
    end

    def join_twin(affiliation, row, label)
      twin = Affiliation.find_by(affiliation.attributes.slice(*%w[type person_id organization_id start_date end_date inactive title]))
      return failed(affiliation, label) unless twin

      twin.update!(filemaker_code: Affiliation.join_filemaker_codes(twin.filemaker_code, row.fm_id))
      note(twin, row)
      @imported.add(row.fm_id, twin.id)
      record(:merged, "#{label} → identical to affiliation ##{twin.id}")
    end

    def log_creations
      @created.each_value do |affiliation|
        properties = Analytics::EventBuilder.lifecycle("create", affiliation)[:properties]
          .merge(attributes: affiliation.attributes.except("created_at", "updated_at").compact_blank,
                 source: self.class::SOURCE, run: @run)
        tracker_for(affiliation.created_by_id).track(PersonnelImportNote::CREATE_EVENT, properties.compact, time: affiliation.created_at)
      end
    ensure
      @created.clear
    end

    def tracker_for(user_id)
      @trackers[user_id] ||= Ahoy::Tracker.new(user: user_id && User.find_by(id: user_id))
    end

    def skip(label, reason, detail = nil)
      @skip_reasons[reason] += 1
      record(:skipped, [ "#{label}: #{reason}", detail ].compact.join(" — "))
    end

    def failed(affiliation, label)
      record(:failed, "#{label}: #{affiliation.errors.full_messages.to_sentence.presence || "not saved"}")
    end

    def record(outcome, message)
      @results[outcome] << message
      nil
    end
  end
end
