# One-off, run right after the deploy that renames `reports` to `workshop_monthly_reports`:
#   1. Every polymorphic `*_type` column that names a monthly report as "Report" (STI base
#      class) or "MonthlyReport" (old class name) is rewritten to "WorkshopMonthlyReport".
#      Only rows whose id is a current workshop monthly report change; anything else is
#      listed and left alone.
#   2. Each file still attached as a report's old `form_file` (signed releases) moves onto a
#      new gallery asset of that report, so it shows on the report page. The stored file is
#      re-pointed, not copied.
#
# Dry-run by default. Set DRY_RUN=false to write changes.
#   bin/rails runner scripts/finish_workshop_monthly_reports_rename.rb
#   DRY_RUN=false bin/rails runner scripts/finish_workshop_monthly_reports_rename.rb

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

puts "#{dry_run ? "DRY RUN — " : ""}1. Repointing #{old_types.join(" / ")} → #{new_type}"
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

puts
puts "2. Moving old form files onto gallery assets"
form_files = ActiveStorage::Attachment.includes(:blob)
  .where(record_type: [ *old_types, new_type ], name: "form_file")
  .where("record_id IN (#{report_ids})")
form_files.each do |attachment|
  report = WorkshopMonthlyReport.find(attachment.record_id)
  puts format("  report %-6d %s", report.id, attachment.blob.filename)
  next if dry_run

  ActiveRecord::Base.transaction do
    asset = ActiveRecord::Base.no_touching do
      GalleryAsset.create!(owner: report, created_by_id: report.created_by_id, created_at: attachment.created_at)
    end
    attachment.update_columns(record_type: "Asset", record_id: asset.id, name: "file")
  end
end
puts "  none" if form_files.none?

puts(dry_run ? "\nDRY RUN — nothing written. Set DRY_RUN=false to execute." :
               "\nRepointed #{total} rows and moved #{form_files.size} form files.")
