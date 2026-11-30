# Re-time imported registrations to Pacific midnight, the way the importer stamps them since PR #3075.
# Imports used to stamp the sign-up day (and survey/certificate days) at midnight UTC, which is the
# afternoon before in Pacific — so anything reading the day in Pacific got the day before.
#
# Run order: fix_on_demand_2026_sign_up_times.rb → this script → link_old_jas_to_registrations.rb
# → ja_start_dates_from_registration.rb.
#
# Rails console — paste this whole block at once.
# 1. Paste as-is (DRY_RUN = true) and read the report — nothing is written.
# 2. Change DRY_RUN to false and paste again. One transaction. Re-running is a no-op.
#
# In scope: event registrations whose created_at, post_survey_completed_at or certificate_sent_at is
# exactly 00:00:00.000000 UTC — only an import writes that. Each moves to midnight Pacific of the
# same day (07:00 or 08:00 UTC), so the "Registered on" day on the ticket doesn't change.
#
# Writes with update_columns (no callbacks — nothing else depends on these times), stamping
# updated_at and updated_by (Settings import user). Change logs skip created_at, so the audit
# is one autochange.event_registration summary event listing every change.
eval(<<~'RETIME_IMPORTED', TOPLEVEL_BINDING)
  DRY_RUN = true
  LIST_ALL = false
  COLUMNS = %w[created_at post_survey_completed_at certificate_sent_at].freeze
  SOURCE = "retime_imported_registrations"

  user = Setting.import_user or raise "Pick an import user in App settings (Default people) first."
  zone = ActiveSupport::TimeZone[Event::PROGRAM_ZONE]
  midnight_utc = ->(column) { "event_registrations.#{column} = DATE(event_registrations.#{column})" }

  scope = EventRegistration.where(COLUMNS.map { |column| midnight_utc.(column) }.join(" OR "))
  regs = scope.includes(:event).order(:id).to_a

  changes = regs.map do |reg|
    moved = COLUMNS.each_with_object({}) do |column, out|
      at = reg[column]
      next unless at && at.utc == at.utc.beginning_of_day

      out[column] = [ at, at.utc.to_date.in_time_zone(zone) ]
    end
    [ reg, moved ]
  end.reject { |_, moved| moved.empty? }

  lines = [ "#{changes.size} registrations with a midnight-UTC time." ]
  COLUMNS.each do |column|
    lines << "  #{changes.count { |_, moved| moved.key?(column) }.to_s.rjust(5)}  #{column}"
  end
  lines << "" << (LIST_ALL ? "All:" : "First 20 (LIST_ALL = true for all):")
  (LIST_ALL ? changes : changes.first(20)).each do |reg, moved|
    detail = moved.map { |column, (from, to)| "#{column} #{from.utc.strftime('%F %R')} UTC → #{to.strftime('%F %R %Z')}" }
    lines << "  reg #{reg.id} — #{reg.event&.title} (event #{reg.event_id}) · #{detail.join(' · ')}"
  end

  unless DRY_RUN
    ActiveRecord::Base.transaction do
      now = Time.current
      changes.each do |reg, moved|
        reg.update_columns(moved.transform_values(&:last).merge("updated_at" => now, "updated_by_id" => user.id))
      end
      Ahoy::Tracker.new(user:).track(
        "autochange.event_registration", source: SOURCE, reason: "imported_at_midnight_utc",
        change: "retimed_to_pacific_midnight", count: changes.size,
        changes: changes.map { |reg, moved| [ reg.id, moved.transform_values { |(from, to)| [ from.utc.iso8601, to.utc.iso8601 ] } ] }
      )
    end
  end

  lines << ""
  lines << if DRY_RUN
    "#{changes.size} registrations would be re-timed — DRY RUN, nothing written. Set DRY_RUN = false and paste again."
  else
    "#{changes.size} registrations re-timed, credited to #{user.email}. Now run link_old_jas_to_registrations.rb."
  end
  puts lines
RETIME_IMPORTED
nil
