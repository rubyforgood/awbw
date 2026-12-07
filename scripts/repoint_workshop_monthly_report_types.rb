# One-off, run right after the deploy that renames `reports` to `workshop_monthly_reports`:
# every polymorphic `*_type` column that names a monthly report as "Report" (STI base class)
# or "MonthlyReport" (old class name) is rewritten to "WorkshopMonthlyReport". Only rows whose
# id is a current workshop monthly report change; anything else is listed and left alone.
#
# Dry-run by default. Set DRY_RUN=false to write changes.
#   bin/rails runner scripts/repoint_workshop_monthly_report_types.rb
#   DRY_RUN=false bin/rails runner scripts/repoint_workshop_monthly_report_types.rb

dry_run = ENV["DRY_RUN"] != "false"
old_types = %w[Report MonthlyReport]
new_type = "WorkshopMonthlyReport"
conn = ActiveRecord::Base.connection
quoted_old = old_types.map { |type| conn.quote(type) }.join(", ")
report_ids = "SELECT id FROM workshop_monthly_reports"

pairs = conn.tables.sort.flat_map do |table|
  columns = conn.columns(table).map(&:name)
  columns.grep(/_type\z/).filter_map do |type_column|
    id_column = type_column.delete_suffix("_type") + "_id"
    [ table, type_column, id_column ] if columns.include?(id_column)
  end
end

puts "#{dry_run ? "DRY RUN — " : ""}repointing #{old_types.join(" / ")} → #{new_type}"
total = 0
pairs.each do |table, type_column, id_column|
  from = "FROM #{conn.quote_table_name(table)} WHERE #{type_column} IN (#{quoted_old})"
  matching = conn.select_value("SELECT COUNT(*) #{from} AND #{id_column} IN (#{report_ids})").to_i
  stray = conn.select_value("SELECT COUNT(*) #{from} AND #{id_column} NOT IN (#{report_ids})").to_i
  next if matching.zero? && stray.zero?

  changed = if dry_run || matching.zero?
    matching
  else
    conn.update("UPDATE #{conn.quote_table_name(table)} SET #{type_column} = #{conn.quote(new_type)} " \
                "WHERE #{type_column} IN (#{quoted_old}) AND #{id_column} IN (#{report_ids})")
  end
  total += changed
  puts format("  %-50s %7d %s%s", "#{table}.#{type_column}", changed, dry_run ? "to repoint" : "repointed",
              stray.positive? ? "  (#{stray} point at no workshop monthly report — left as-is)" : "")
end
puts "  none" if total.zero?
puts(dry_run ? "\nDRY RUN — nothing written. Set DRY_RUN=false to execute." : "\nRepointed #{total} rows.")
