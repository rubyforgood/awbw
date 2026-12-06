module AffiliationServices
  # ADR-0011 layer 2: dates the end of each Facilitator affiliation layer 1 imported from an
  # Inactive Personnel row. Program status reads only dates, so until this runs those rows count
  # as running. The date comes from PersonnelEnd; a comment names which evidence it came from,
  # in the wording the affiliations index filters on. A row with an end date is left alone, so a
  # rerun changes nothing.
  #
  # Activity: its saves log nothing; the task logs one summary event.
  class EndImportedPersonnel
    include BatchTransaction

    OUTCOMES = %i[ended no_evidence no_personnel_row failed].freeze
    CERTAIN_SOURCES = %i[project_closed notes never_started].freeze

    attr_reader :results, :sources

    def initialize(progress: nil, dry_run: false)
      @progress = progress
      @dry_run = dry_run
      @results = OUTCOMES.index_with { [] }
      @sources = Hash.new(0)
    end

    def call
      ends = PersonnelEnd.new
      read = 0
      Current.set(source: nil, user: nil) do
        candidates.find_in_batches(batch_size: ImportPersonnel::BATCH_SIZE) do |affiliations|
          rows = FmPersonnel.where(fm_id: affiliations.flat_map(&:filemaker_codes)).index_by(&:fm_id)
          in_batch_transaction do
            ActiveRecord::Base.no_touching { affiliations.each { |affiliation| end_one(affiliation, rows, ends) } }
          end
          read += affiliations.size
          @progress&.call(read)
        end
      end
      self
    end

    def candidates
      Affiliation.facilitators.where(inactive: true, end_date: nil).where("affiliations.filemaker_code REGEXP '(^|,)[[:space:]]*PS'")
    end

    private

    def end_one(affiliation, rows, ends)
      label = "affiliation ##{affiliation.id} #{affiliation.filemaker_code}"
      row = affiliation.filemaker_codes.filter_map { |code| rows[code] }.first
      return record(:no_personnel_row, label) unless row

      ends_on, source = ends.for(row)
      return record(:no_evidence, label) unless source

      affiliation.assign_attributes(end_date: ends_on, inactive_supplied: true)
      return record(:failed, "#{label}: #{affiliation.errors.full_messages.to_sentence}") unless affiliation.save

      affiliation.comments.create!(topic: PersonnelImportNote::COMMENT_TOPIC, body: end_note(ends_on, source))
      @sources[source] += 1
      record(:ended, "#{label} → #{ends_on.iso8601} (#{source})")
    end

    def end_note(ends_on, source)
      note = "Ends #{ends_on.iso8601}, #{PersonnelImportNote.end_phrase(source)}"
      CERTAIN_SOURCES.include?(source) ? note : "#{note} FileMaker recorded that they stopped, but not when."
    end

    def record(outcome, message)
      @results[outcome] << message
      nil
    end
  end
end
