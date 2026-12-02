module OrganizationServices
  # When an organization first connected with AWBW, read from the FileMaker archive and the
  # portal. The earliest credible date across the sources wins; within a source an
  # organization's earliest date across its codes counts. Bulk-load days and dates outside
  # AWBW's lifetime (mis-keyed two-digit years) aren't credible, except that the portal's own
  # created date is the last resort and may fall on a bulk-load day.
  class ConnectedDates
    include FilemakerValues

    SOURCES = {
      rolodex: "earliest Rolodex contact",
      fm_organization: "FileMaker organization created",
      monthly_report: "earliest monthly report",
      project_entered: "program record entered",
      project_start: "program start",
      portal_created: "portal record created",
      affiliation: "earliest affiliation"
    }.freeze
    BULK_LOAD_DATES = [ Date.new(2016, 1, 27), Date.new(2016, 1, 28) ].freeze
    EARLIEST_CREDIBLE = Date.new(1991, 1, 1)
    MONTH_NUMBERS = Date::ABBR_MONTHNAMES.each_with_index.filter_map { |name, number| [ name.downcase, number ] if name }
                                        .to_h
                                        .merge(Date::MONTHNAMES.each_with_index.filter_map { |name, number| [ name.downcase, number ] if name }.to_h)
                                        .freeze
    JSON_FIELDS = %w[OrgID DateEntered CreationDate StartDate ProjectID Year Month]
      .index_with { |field| Arel.sql("JSON_UNQUOTE(JSON_EXTRACT(data, '$.#{field}'))") }.freeze

    Result = Data.define(:date, :source)

    def result_for(organization)
      codes = organization.filemaker_codes
      SOURCES.each_key.filter_map do |source|
        date = credible(dates_for(source, organization, codes), source)
        Result.new(date:, source:) if date
      end.min_by(&:date)
    end

    private

    def dates_for(source, organization, codes)
      case source
      when :portal_created then [ organization.created_at&.to_date ]
      when :affiliation then [ affiliation_index[organization.id] ]
      else codes.map { |code| index(source)[code] }
      end
    end

    def credible(dates, source)
      dates.compact
           .select { |date| date.between?(EARLIEST_CREDIBLE, Date.current) }
           .reject { |date| source != :portal_created && BULK_LOAD_DATES.include?(date) }
           .min
    end

    def index(source)
      @indexes ||= {}
      @indexes[source] ||= case source
      when :rolodex then date_index(FmRolodex, json("OrgID"), json("DateEntered"), source)
      when :fm_organization then date_index(FmOrganization, :fm_id, json("CreationDate"), source)
      when :monthly_report then monthly_report_index(source)
      when :project_entered then date_index(FmProject, :fm_id, json("DateEntered"), source)
      when :project_start then date_index(FmProject, :fm_id, json("StartDate"), source)
      end
    end

    def date_index(model, code_column, date_column, source)
      model.pluck(code_column, date_column).each_with_object({}) do |(code, raw), index|
        date = credible([ parse_date(raw) ], source)
        code = code.to_s.strip
        index[code] = [ index[code], date ].compact.min if date && code.present?
      end
    end

    def monthly_report_index(source)
      FmService.pluck(json("ProjectID"), json("Year"), json("Month")).each_with_object({}) do |(code, year, month), index|
        year = year.to_s.strip
        number = month_number(month)
        next unless year.match?(/\A\d{4}\z/) && number && Date.valid_date?(year.to_i, number, 1)

        date = credible([ Date.new(year.to_i, number, 1) ], source)
        code = code.to_s.strip
        index[code] = [ index[code], date ].compact.min if date && code.present?
      end
    end

    def month_number(value)
      value = value.to_s.strip
      return value.to_i if value.match?(/\A\d{1,2}\z/)

      MONTH_NUMBERS[value.downcase]
    end

    def affiliation_index
      @affiliation_index ||= Affiliation.where.not(start_date: nil).group(:organization_id).minimum(:start_date)
    end

    def json(field)
      JSON_FIELDS.fetch(field)
    end
  end
end
