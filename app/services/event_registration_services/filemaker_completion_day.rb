module EventRegistrationServices
  # The day a FileMaker on-demand participant row says the training was completed, and which
  # field said so (ADR-0012 D4). Staff mark completion by adding "COMPLETED" to the row's notes,
  # rarely with a date, so the row's last save is the closest record of when they wrote it.
  class FilemakerCompletionDay
    SOURCES = {
      notes: "a date beside \"completed\" in the notes",
      saved: "the day FileMaker last saved the row",
      registered: "the sign-up day"
    }.freeze
    NOTED_DATE = %r{complet\w*\W{0,3}(?:on\s+)?(\d{1,2}/\d{1,2}/\d{2,4})|(\d{1,2}/\d{1,2}/\d{2,4})\W{0,3}complet}i

    def self.call(data, registered_on:)
      new(data, registered_on:).call
    end

    def initialize(data, registered_on:)
      @data = data || {}
      @registered_on = registered_on
    end

    def call
      noted = noted_on
      return [ noted, :notes ] if noted

      saved = FilemakerValues.parse_date(@data["DateTimeModified"])
      return [ saved, :saved ] if plausible?(saved)

      [ @registered_on, :registered ]
    end

    private

    def noted_on
      @data["Notes"].to_s.scan(NOTED_DATE).filter_map { |dates| FilemakerValues.parse_date(dates.compact.first) }
        .select { |day| plausible?(day) }.max
    end

    def plausible?(day)
      day.present? && day <= Event.program_today && (@registered_on.nil? || day >= @registered_on)
    end
  end
end
