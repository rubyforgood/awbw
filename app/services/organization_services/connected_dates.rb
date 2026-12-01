module OrganizationServices
  # When an organization first connected with AWBW, read from the FileMaker archive and the
  # portal. Sources are tried in order and the first with a credible date wins; within a
  # source an organization's earliest date across its codes counts. Bulk-load days and dates
  # outside AWBW's lifetime (mis-keyed two-digit years) aren't credible.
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
    JSON_FIELDS = %w[OrgID DateEntered CreationDate StartDate ProjectID Year Month]
      .index_with { |field| Arel.sql("JSON_UNQUOTE(JSON_EXTRACT(data, '$.#{field}'))") }.freeze

    Result = Data.define(:date, :source)

    def result_for(organization)
      codes = organization.filemaker_codes
      SOURCES.each_key do |source|
        date = credible(dates_for(source, organization, codes))
        return Result.new(date:, source:) if date
      end
      nil
    end

    private

    def dates_for(source, organization, codes)
      case source
      when :portal_created then [ organization.created_at&.to_date ]
      when :affiliation then [ affiliation_index[organization.id] ]
      else codes.map { |code| index(source)[code] }
      end
    end

    def credible(dates)
      dates.compact.reject { |date| BULK_LOAD_DATES.include?(date) || !date.between?(EARLIEST_CREDIBLE, Date.current) }.min
    end

    def index(source)
      @indexes ||= {}
      @indexes[source] ||= case source
      when :rolodex then date_index(FmRolodex, json("OrgID"), json("DateEntered"))
      when :fm_organization then date_index(FmOrganization, :fm_id, json("CreationDate"))
      when :monthly_report then monthly_report_index
      when :project_entered then date_index(FmProject, :fm_id, json("DateEntered"))
      when :project_start then date_index(FmProject, :fm_id, json("StartDate"))
      end
    end

    def date_index(model, code_column, date_column)
      model.pluck(code_column, date_column).each_with_object({}) do |(code, raw), index|
        date = credible([ parse_date(raw) ])
        code = code.to_s.strip
        index[code] = [ index[code], date ].compact.min if date && code.present?
      end
    end

    def monthly_report_index
      FmService.pluck(json("ProjectID"), json("Year"), json("Month")).each_with_object({}) do |(code, year, month), index|
        year = year.to_s.strip
        month = month.to_s.strip
        next unless year.match?(/\A\d{4}\z/) && month.match?(/\A\d{1,2}\z/) && Date.valid_date?(year.to_i, month.to_i, 1)

        date = credible([ Date.new(year.to_i, month.to_i, 1) ])
        code = code.to_s.strip
        index[code] = [ index[code], date ].compact.min if date && code.present?
      end
    end

    def affiliation_index
      @affiliation_index ||= Affiliation.where.not(start_date: nil).group(:organization_id).minimum(:start_date)
    end

    def json(field)
      JSON_FIELDS.fetch(field)
    end
  end
end
