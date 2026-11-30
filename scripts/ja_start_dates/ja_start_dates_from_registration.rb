# Give job affiliations (JAs) made by a registration a start date: the day the person registered.
#
# Rails console — paste this whole block at once.
# 1. Paste as-is (DRY_RUN = true) and read the report — nothing is written.
# 2. Change DRY_RUN to false and paste again. One transaction. Re-running is a no-op.
#
# In scope: JAs (type job, PR #3076) linked to a registration
# (affiliations.event_registration_id), with no start date yet.
#
# Registration date: created_at's day in Pacific (Event::PROGRAM_ZONE). A transferred registration uses
# the first registration in its chain — the same rule as EventRegistration#registered_on.
# Run order: retime_imported_registrations.rb → link_old_jas_to_registrations.rb → this script.
# Stops if any registration still carries a midnight-UTC import time (it'd date a day early).
#
# Skipped (listed):
#   - already has a start date (set OVERWRITE = true to replace dates that differ)
#   - ends before the registration date (start would land after end)
#   - an identical JA already exists with that date (Affiliation#skip_if_duplicate aborts the save)
#
# Audit: <= PER_RECORD_EVENT_LIMIT changes → one update.affiliation Ahoy event each, credited to
# the Settings import user. More → no per-record events; one autochange.affiliation summary
# event listing every change (id, old start, new start).
#
# Side effect: Affiliation#sync_organization_affiliation_dates moves an org's start_date to its
# earliest affiliation start, so orgs can get an earlier start date. The dry run lists them.
eval(<<~'JA_START_DATES', TOPLEVEL_BINDING)
  DRY_RUN = true
  OVERWRITE = false
  PER_RECORD_EVENT_LIMIT = 100
  SOURCE = "ja_start_dates_from_registration"

  user = Setting.import_user or raise "Pick an import user in App settings (Default people) first."

  original = lambda do |reg|
    seen = Set.new
    while reg.transferred_from_registration && seen.add?(reg.id)
      reg = reg.transferred_from_registration
    end
    reg
  end
  if EventRegistration.where("event_registrations.created_at = DATE(event_registrations.created_at)").exists?
    raise "Run retime_imported_registrations.rb first — some registrations still carry a midnight-UTC import time."
  end
  registered_on = ->(reg) { reg.created_at.in_time_zone(Event::PROGRAM_ZONE).to_date }

  jas = Affiliation.jobs.where.not(event_registration_id: nil)
  jas = jas.where(start_date: nil) unless OVERWRITE
  jas = jas.includes(:person, :organization, event_registration: [ :event, :transferred_from_registration ]).order(:id).to_a

  buckets = Hash.new { |h, k| h[k] = [] }
  jas.each do |ja|
    reg = original.(ja.event_registration)
    date = registered_on.(reg)
    bucket =
      if ja.start_date == date then :same
      elsif ja.start_date.present? && !OVERWRITE then :has_start
      elsif ja.end_date && ja.end_date < date then :ends_before
      else :update
      end
    buckets[bucket] << [ ja, reg, date, ja.start_date ]
  end

  label = lambda do |ja, reg, date, old_start|
    "  JA #{ja.id} — person #{ja.person_id} #{ja.person&.name} · org #{ja.organization_id} #{ja.organization&.name} · " \
      "\"#{ja.title}\" · #{old_start || 'no start'}–#{ja.end_date || 'open'} → start #{date} · " \
      "reg #{reg.id} (#{reg.event&.title})#{reg.id == ja.event_registration_id ? '' : " via transfer reg #{ja.event_registration_id}"}"
  end

  # Orgs whose start_date the callback would move earlier.
  org_shifts = buckets[:update].group_by { |ja, _, _| ja.organization }.filter_map do |org, rows|
    others = Affiliation.where(organization_id: org.id).where.not(id: rows.map { |ja, _, _| ja.id }).minimum(:start_date)
    earliest = [ others, *rows.map { |row| row[2] } ].compact.min
    "  org #{org.id} #{org.name}: #{org.start_date || 'none'} → #{earliest}" if earliest != org.start_date
  end

  per_record = buckets[:update].size <= PER_RECORD_EVENT_LIMIT
  updated = []
  duplicates = []
  unless DRY_RUN
    tracker = Ahoy::Tracker.new(user:)
    if per_record
      Current.user = user
      Current.source = SOURCE
    end
    begin
      ActiveRecord::Base.transaction do
        buckets[:update].each do |ja, reg, date, old|
          saved = Analytics::LifecycleBuffer.tagging(reason: "registration_date", registration_id: reg.id) do
            ja.update(start_date: date, updated_by_id: user.id)
          end
          saved ? updated << [ ja.id, old, date ] : duplicates << [ ja, reg, date, old ]
        end
        unless per_record
          tracker.track("autochange.affiliation", source: SOURCE, reason: "registration_date",
                        change: "start_date_set_to_registration_date", count: updated.size, changes: updated)
        end
      end
      Analytics::LifecycleBuffer.flush_to(tracker)
    ensure
      Analytics::LifecycleBuffer.store.clear
      Current.reset
    end
  end

  titles = {
    same: "Skipped — already starts on the registration date",
    has_start: "Skipped — already has a start date (OVERWRITE = false)",
    ends_before: "Skipped — ends before the registration date",
    update: DRY_RUN ? "WILL SET start date" : "Set start date"
  }
  lines = [ "#{jas.size} registration-linked JAs in scope." ]
  titles.each do |key, title|
    lines << "" << "#{title}: #{buckets[key].size}"
    buckets[key].each { |row| lines << label.(*row) } unless key == :same
  end
  if duplicates.any?
    lines << "" << "Skipped — identical JA already exists with that date: #{duplicates.size}"
    duplicates.each { |row| lines << label.(*row) }
  end
  lines << "" << "Org start dates that move: #{org_shifts.size}" << org_shifts
  lines << ""
  lines << "Audit: #{per_record ? 'one update.affiliation event per JA' : 'one autochange.affiliation summary event'}"
  lines << if DRY_RUN
    "#{buckets[:update].size} JAs would get a start date — DRY RUN, nothing written. Set DRY_RUN = false and paste again."
  else
    "#{updated.size} JAs updated, credited to #{user.email}. #{duplicates.size} skipped as duplicates."
  end
  puts lines.flatten
JA_START_DATES
nil
