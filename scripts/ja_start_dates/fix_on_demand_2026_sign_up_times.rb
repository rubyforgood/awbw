# Fix the sign-up time on registrations fm:on_demand_2026 created: set it to FileMaker's
# DateEntered, read month-first and in Pacific.
# The task read "3/4/2026" day-first (April 3), and a day past 12 failed so it used the import
# time instead; it also took the clock as UTC. PR #3075 fixes the task itself.
#
# Run order: this script → retime_imported_registrations.rb → link_old_jas_to_registrations.rb
# → ja_start_dates_from_registration.rb.
#
# Rails console — paste this whole block at once.
# 1. Paste as-is (DRY_RUN = true) and read the report — nothing is written. The fix list prints
#    LAST, so it's at the bottom of the console.
# 2. Change DRY_RUN to false and paste again. One transaction. Re-running is a no-op.
#
# In scope: registrations carrying a FileMaker participant code from FM_EVENT_ID.
# The task's change logs were never saved, so "the task made it" is read from the time:
#   - created_at equals what the task's old parse gives for DateEntered → the task made it.
#   - The old parse failed (day past 12) → the task used the import time. Treated as the task's
#     when created on or after TASK_FIRST_RUN and the person has no registration form
#     submission for the event (a portal sign-up has one).
# Left alone (listed): portal sign-ups the task only adopted, unreadable DateEntered, and
# import-time registrations that do have a form submission.
#
# Writes with update_columns (no callbacks), stamping updated_at and updated_by (Settings import
# user). Change logs skip created_at, so the audit is one autochange.event_registration summary
# event listing every change.
eval(<<~'FIX_ON_DEMAND_TIMES', TOPLEVEL_BINDING)
  DRY_RUN = true
  FM_EVENT_ID = "E4014"
  TASK_FIRST_RUN = Date.new(2026, 11, 11)
  SOURCE = "fix_on_demand_2026_sign_up_times"

  user = Setting.import_user or raise "Pick an import user in App settings (Default people) first."
  zone = ActiveSupport::TimeZone[Event::PROGRAM_ZONE]

  # Same reading as FilemakerValues.parse_time (PR #3075), inlined so this runs before that deploys.
  archive_time = lambda do |value|
    date_part, time_part = value.to_s.strip.split(/\s+/, 2)
    date = FilemakerValues.parse_date(date_part)
    next if date.nil?

    midnight = date.in_time_zone(zone)
    clock = (Time.zone.parse(time_part) if time_part.present?) rescue nil
    clock ? midnight.change(hour: clock.hour, min: clock.min, sec: clock.sec) : midnight
  end
  old_parse = ->(value) { Time.zone.parse(value.to_s) rescue nil }
  fmt = ->(time) { time&.in_time_zone(zone)&.strftime("%Y-%m-%d %H:%M %Z") || "—" }

  rows = FmParticipant.find_by_data("EventID", FM_EVENT_ID).order(:fm_id).to_a
  raise "No FileMaker participants for #{FM_EVENT_ID}." if rows.empty?

  buckets = Hash.new { |h, k| h[k] = [] }
  rows.each do |row|
    entered = (row.data || {})["DateEntered"]
    EventRegistration.with_filemaker_code(row.fm_id).includes(:registrant, :event).each do |reg|
      correct = archive_time.(entered)
      was = old_parse.(entered)
      task_made =
        if was
          reg.created_at == was
        else
          reg.created_at.in_time_zone(zone).to_date >= TASK_FIRST_RUN &&
            !FormSubmission.where(person_id: reg.registrant_id, event_id: reg.event_id).exists?
        end
      bucket =
        if correct.nil? then :unreadable
        elsif reg.created_at == correct then :ok
        elsif !task_made then (was ? :adopted : :import_time_with_submission)
        else :fix
        end
      buckets[bucket] << [ row, reg, entered, correct, reg.created_at ]
    end
  end

  label = lambda do |row, reg, entered, correct, portal_at|
    "  reg #{reg.id} — #{row.fm_id} #{reg.registrant&.full_name} · DateEntered #{entered.inspect} · " \
      "portal #{fmt.(portal_at)} → archive #{fmt.(correct)}"
  end

  titles = {
    ok: "Already right",
    adopted: "Left alone — a portal sign-up the task only adopted",
    import_time_with_submission: "Left alone — import-day time but has a form submission (check by hand)",
    unreadable: "Left alone — DateEntered unreadable",
    fix: DRY_RUN ? "WILL FIX" : "Fixed"
  }

  changes = buckets[:fix].map { |_, reg, _, correct, portal_at| [ reg, portal_at, correct ] }
  unless DRY_RUN
    ActiveRecord::Base.transaction do
      now = Time.current
      changes.each { |reg, _, correct| reg.update_columns(created_at: correct, updated_at: now, updated_by_id: user.id) }
      Ahoy::Tracker.new(user:).track(
        "autochange.event_registration", source: SOURCE, reason: "fm_date_entered_misread",
        change: "created_at_set_from_archive", count: changes.size,
        changes: changes.map { |reg, from, to| [ reg.id, from.utc.iso8601, to.utc.iso8601 ] }
      )
    end
  end

  lines = [ "#{rows.size} FileMaker rows for #{FM_EVENT_ID}; #{buckets.values.sum(&:size)} coded registrations." ]
  titles.each do |key, title|
    lines << "" << "#{title}: #{buckets[key].size}"
    buckets[key].each { |row| lines << label.(*row) } unless key == :ok
  end
  day_moves = changes.count { |_, from, to| from.in_time_zone(zone).to_date != to.to_date }
  lines << ""
  lines << "#{day_moves} of #{changes.size} change the sign-up day; the rest only the time."
  lines << if DRY_RUN
    "#{changes.size} registrations would be fixed — DRY RUN, nothing written. Set DRY_RUN = false and paste again."
  else
    "#{changes.size} registrations fixed, credited to #{user.email}. Now run retime_imported_registrations.rb."
  end
  puts lines
FIX_ON_DEMAND_TIMES
nil
