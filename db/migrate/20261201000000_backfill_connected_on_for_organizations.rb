class BackfillConnectedOnForOrganizations < ActiveRecord::Migration[8.1]
  class OrganizationRow < ActiveRecord::Base
    self.table_name = "organizations"
  end

  class FmRolodexRow < ActiveRecord::Base
    self.table_name = "fm_rolodexes"
  end

  class FmOrganizationRow < ActiveRecord::Base
    self.table_name = "fm_organizations"
  end

  class FmProjectRow < ActiveRecord::Base
    self.table_name = "fm_projects"
  end

  class FmServiceRow < ActiveRecord::Base
    self.table_name = "fm_services"
  end

  class AffiliationRow < ActiveRecord::Base
    self.table_name = "affiliations"
  end

  DATE_FORMATS = %w[%m/%d/%Y %Y-%m-%d %m-%d-%Y %Y/%m/%d].freeze

  def up
    dates_by_priority = [
      date_index(FmRolodexRow, "OrgID", "DateEntered"),
      date_index(FmOrganizationRow, :fm_id, "CreationDate", reject_year: 2016),
      service_date_index,
      date_index(FmProjectRow, :fm_id, "DateEntered"),
      date_index(FmProjectRow, :fm_id, "StartDate")
    ]
    affiliation_dates = AffiliationRow.where.not(start_date: nil).group(:organization_id).minimum(:start_date)

    OrganizationRow.where(connected_on: nil).find_each do |organization|
      codes = organization.filemaker_code.to_s.split(",").map(&:strip)
      date = dates_by_priority.lazy.map { |index| codes.filter_map { |code| index[code] }.min }.find(&:present?)
      date ||= organization.created_at&.to_date
      date ||= affiliation_dates[organization.id]
      organization.update_columns(connected_on: date) if date
    end
  end

  private

  def date_index(model, key, field, reject_year: nil)
    index = {}
    model.find_each do |row|
      date = parse_date(row.data[field])
      next unless date && date.year != reject_year

      code = (key == :fm_id ? row.fm_id : row.data[key]).to_s.strip
      index[code] = [ index[code], date ].compact.min if code.present?
    end
    index
  end

  def service_date_index
    index = {}
    FmServiceRow.find_each do |row|
      data = row.data
      year = Integer(data["Year"], 10) rescue nil
      month = Integer(data["Month"], 10) rescue nil
      next unless year && month && Date.valid_date?(year, month, 1)

      code = data["ProjectID"].to_s.strip
      date = Date.new(year, month, 1)
      index[code] = [ index[code], date ].compact.min if code.present?
    end
    index
  end

  def parse_date(value)
    value = value.to_s.strip
    return if value.blank?

    DATE_FORMATS.each do |format|
      parts = Date._strptime(value, format)
      next unless parts && !parts[:leftover].to_s.match?(/\A\d/)

      year = parts[:year]
      year += year < 10 ? 2000 : 1900 if year < 100
      return Date.new(year, parts[:mon], parts[:mday])
    rescue Date::Error, TypeError
      next
    end
    nil
  end
end
