module AffiliationServices
  # ADR-0011 layer 3, end: dates the end of each job affiliation ImportPeopleToOrgs flagged
  # inactive because its row's notes say the person left. FileMaker never recorded the day, so it
  # ends on the day staff last saved the row, when they already knew; a comment says so. A row with
  # an end date is left alone, so a rerun changes nothing.
  #
  # Activity: its saves log nothing; the task logs one summary event.
  class EndImportedPeopleToOrgs
    include FilemakerValues
    include BatchTransaction

    OUTCOMES = %i[ended no_evidence failed].freeze

    attr_reader :results

    def initialize(progress: nil, dry_run: false)
      @progress = progress
      @dry_run = dry_run
      @results = OUTCOMES.index_with { [] }
    end

    def call
      read = 0
      Current.set(source: nil, user: nil) do
        candidates.find_in_batches(batch_size: ImportPersonnel::BATCH_SIZE) do |affiliations|
          rows = FmPeopleToOrganization.where(fm_id: affiliations.flat_map(&:filemaker_codes)).index_by(&:fm_id)
          in_batch_transaction do
            ActiveRecord::Base.no_touching { affiliations.each { |affiliation| end_one(affiliation, rows) } }
          end
          read += affiliations.size
          @progress&.call(read)
        end
      end
      self
    end

    def candidates
      Affiliation.jobs.where(inactive: true, end_date: nil).with_code_in_archive(FmPeopleToOrganization)
    end

    private

    def end_one(affiliation, rows)
      label = "affiliation ##{affiliation.id} #{affiliation.filemaker_code}"
      ends_on = affiliation.filemaker_codes.filter_map { |code| rows[code] }
        .select { |row| row.data["Notes"].to_s.match?(PersonnelEnd::LEFT_NOTE) }
        .filter_map { |row| parse_date(row.data["ModificationTimeStamp"]) }.max
      return record(:no_evidence, label) unless ends_on

      affiliation.assign_attributes(end_date: ends_on, inactive_supplied: true)
      return record(:failed, "#{label}: #{affiliation.errors.full_messages.to_sentence.presence || "identical to another affiliation"}") unless affiliation.save

      affiliation.comments.create!(topic: PersonnelImportNote::COMMENT_TOPIC,
                                   body: "Ends #{ends_on.iso8601}, the day FileMaker last saved the row saying they'd left. " \
                                         "FileMaker recorded that they left, but not when.")
      record(:ended, "#{label} → #{ends_on.iso8601}")
    end

    def record(outcome, message)
      @results[outcome] << message
      nil
    end
  end
end
