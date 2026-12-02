module AffiliationServices
  # Takes one import run (ImportPersonnel, or ImportPeopleToOrgs with its archive) back: deletes
  # the affiliations its create events name, with their import comments. Meant for before the
  # later layers touch them, so a row that has changed since (tied to a registration, given a
  # code from outside the archive the run read) is kept and listed.
  class UndoImportPersonnel
    include BatchTransaction

    OUTCOMES = %i[deleted kept missing].freeze

    attr_reader :results

    def initialize(run:, archive: FmPersonnel, dry_run: false)
      @run = run
      @dry_run = dry_run
      @archive = archive
      @results = OUTCOMES.index_with { [] }
    end

    def call
      Current.set(source: nil, user: nil) do
        ids.each_slice(ImportPersonnel::BATCH_SIZE) do |slice|
          found = Affiliation.where(id: slice).index_by(&:id)
          archived = @archive.where(fm_id: found.values.flat_map(&:filemaker_codes)).pluck(:fm_id).to_set
          in_batch_transaction { slice.each { |id| undo_one(id, found[id], archived) } }
        end
      end
      self
    end

    def ids
      @ids ||= Ahoy::Event.where(name: PersonnelImportNote::CREATE_EVENT, resource_type: "Affiliation")
        .where("JSON_UNQUOTE(JSON_EXTRACT(properties, '$.run')) = ?", @run)
        .distinct.pluck(:resource_id)
    end

    private

    def undo_one(id, affiliation, archived)
      return @results[:missing] << "##{id}" unless affiliation

      label = "##{affiliation.id} #{affiliation.filemaker_code}"
      if affiliation.event_registration_id || affiliation.filemaker_codes.any? { |code| !archived.include?(code) }
        @results[:kept] << label
      else
        affiliation.destroy!
        @results[:deleted] << label
      end
    end
  end
end
