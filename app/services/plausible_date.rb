# Dates a person could mean. A typo year (20205, 202) can't be stored or queried in MySQL.
module PlausibleDate
  RANGE = Date.new(1900, 1, 1)..Date.new(2100, 12, 31)
  ERROR_MESSAGE = "must have a year between #{RANGE.min.year} and #{RANGE.max.year}".freeze
  COLUMN_TYPES = %i[date datetime].freeze

  def self.cover?(value)
    RANGE.cover?(value.to_date)
  end

  # A date param, or nil when it's blank, junk, or out of range.
  def self.parse(value)
    date = Date.parse(value.to_s)
    date if cover?(date)
  rescue ArgumentError
    nil
  end

  # Only edited columns, so a legacy out-of-range value doesn't block unrelated saves.
  def self.rejected_attributes(record)
    record.class.columns.filter_map do |column|
      next unless column.type.in?(COLUMN_TYPES) && record.will_save_change_to_attribute?(column.name)

      value = record[column.name]
      column.name if value && !cover?(value)
    end
  end
end
