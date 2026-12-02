module AffiliationServices
  # Takes one layer 1 run (ImportPersonnel) back: deletes the Facilitator affiliations its create
  # events name, with their import comments. Meant for before layers 2 and 3 touch them, so a row
  # that has changed since (tied to a registration, given a code that isn't Personnel's) is kept
  # and listed.
  class UndoImportPersonnel
    OUTCOMES = %i[deleted kept missing].freeze

    attr_reader :results

    def initialize(run:)
      @run = run
      @results = OUTCOMES.index_with { [] }
    end

    def call
      Current.set(source: nil, user: nil) do
        ids.each_slice(ImportPersonnel::BATCH_SIZE) do |slice|
          found = Affiliation.where(id: slice).index_by(&:id)
          ActiveRecord::Base.transaction(requires_new: true) { slice.each { |id| undo_one(id, found[id]) } }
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

    def undo_one(id, affiliation)
      return @results[:missing] << "##{id}" unless affiliation

      label = "##{affiliation.id} #{affiliation.filemaker_code}"
      if affiliation.event_registration_id || affiliation.filemaker_codes.any? { |code| !code.start_with?("PS") }
        @results[:kept] << label
      else
        affiliation.destroy!
        @results[:deleted] << label
      end
    end
  end
end
