module OrganizationServices
  # Fills a blank connected_on from ConnectedDates. A dry run reports what it would write.
  class BackfillConnectedOn
    attr_reader :results

    def initialize(dry_run: true, dates: ConnectedDates.new)
      @dry_run = dry_run
      @dates = dates
      @results = { filled: Hash.new(0), unresolved: 0, sample: [] }
    end

    def call
      Organization.where(connected_on: nil).find_each { |organization| fill(organization) }
      track unless @dry_run
      self
    end

    private

    def fill(organization)
      result = @dates.result_for(organization)
      return @results[:unresolved] += 1 unless result

      @results[:filled][result.source] += 1
      @results[:sample] << "##{organization.id} #{organization.name}: #{result.date} (#{ConnectedDates::SOURCES[result.source]})" if @results[:sample].size < 20
      organization.update_columns(connected_on: result.date) unless @dry_run
    end

    def track
      Ahoy::Tracker.new.track("backfill.organization_connected_on",
                              { filled: @results[:filled], unresolved: @results[:unresolved] })
    end
  end
end
