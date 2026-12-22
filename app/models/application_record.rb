class ApplicationRecord < ActiveRecord::Base
  self.abstract_class = true
  include AhoyTrackable
  include UserStampable

  DATE_RANGE = Date.new(1900, 1, 1)..Date.new(2100, 12, 31)

  validate :edited_dates_have_plausible_years

  # A date param, or nil when it's blank, junk, or outside DATE_RANGE (a typo year can't be queried).
  def self.parse_date(value)
    date = Date.parse(value.to_s)
    date if DATE_RANGE.cover?(date)
  # Past 128 characters Date.parse raises a plain ArgumentError, the parent of Date::Error.
  rescue ArgumentError
    nil
  end

  # Records a search box's text names outright: the exact portal id, or (on
  # FileMaker-coded models) one whole FileMaker code.
  def self.matching_identifier(query)
    query = query.to_s.strip
    matches = []
    matches << where(id: query) if query.match?(/\A\d+\z/)
    matches << with_filemaker_code(query) if respond_to?(:with_filemaker_code) && FilemakerCoded.code_shaped?(query)
    matches.reduce(:or) || none
  end

  # A search box's text search, widened to the record its text names by identifier. The
  # identifier ids come first in their own small query, so the usual text-only search
  # runs unchanged when nothing matches by identifier.
  def self.matching_text_or_identifier(text_scope, query)
    text_matches = public_send(text_scope, query)
    identifier_ids = unscoped.matching_identifier(query).pluck(:id)
    identifier_ids.empty? ? text_matches : where(id: text_matches.select(:id)).or(where(id: identifier_ids))
  end

  # Leads a search's results with records whose column is the query exactly, then those
  # containing it, keeping the relation's existing order after that.
  def self.matches_first(column, query)
    query = query.to_s.strip
    return all if query.blank?

    column = "#{quoted_table_name}.#{connection.quote_column_name(column)}"
    rank = sanitize_sql_array([ "CASE WHEN #{column} = ? THEN 0 WHEN #{column} LIKE ? THEN 1 ELSE 2 END",
                                query, "%#{sanitize_sql_like(query)}%" ])
    reorder(Arel.sql(rank), *all.order_values)
  end

  # Only edited dates are checked, so legacy out-of-range dates don't block unrelated saves.
  def implausible_edited_dates
    self.class.columns.filter_map do |column|
      attr = column.name.to_sym
      next unless column.type.in?(%i[date datetime]) && will_save_change_to_attribute?(attr)

      value = self[attr]
      attr if value && !DATE_RANGE.cover?(value.to_date)
    end
  end

  def bookmarks_count
    if self.respond_to?(:bookmarks)
      self.bookmarks.length
    else
      0
    end
  end

  private

  def edited_dates_have_plausible_years
    implausible_edited_dates.each do |attr|
      errors.add(attr, "must have a year between #{DATE_RANGE.min.year} and #{DATE_RANGE.max.year}")
    end
  end
end
