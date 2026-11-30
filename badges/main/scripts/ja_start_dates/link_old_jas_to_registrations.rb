# Link job affiliations (JAs) a registration created to that registration. Registrations only
# started recording the link on Aug 14, 2026 (PR #2194), so older ones have none.
# Run order: retime_imported_registrations.rb → this script → ja_start_dates_from_registration.rb.
#
# Rails console — paste this whole block at once.
# 1. Paste as-is (DRY_RUN = true) and read the report — nothing is written. The link list prints
#    LAST, so it's at the bottom of the console.
# 2. Change DRY_RUN to false and paste again. One transaction. Re-running is a no-op.
#
# In scope: every JA (type job, PR #3076) with no registration link. Set
# CREATED_BEFORE to a time to narrow it; nil checks all.
#
# Matched to a registration when the JA was created within WINDOW of either:
#   - the person registering (the form made it), or
#   - an admin linking that org to the registration (event_registration_organizations.created_at).
# Both write the JA in the same request, so the times are seconds apart.
# The registration must be the person's and link the JA's organization.
#
# Left alone (listed): matches several registrations — staff pick. Not matched: counted only
# (hand-entered, FileMaker, or a JA the person already held); set LIST_UNMATCHED = true to list them.
#
# Audit: <= PER_RECORD_EVENT_LIMIT links → one update.affiliation Ahoy event each, credited to the
# Settings import user. More → one autochange.affiliation summary event listing every link.
eval(<<~'LINK_OLD_JAS', TOPLEVEL_BINDING)
  DRY_RUN = true
  LIST_UNMATCHED = false
  CREATED_BEFORE = nil
  WINDOW = 10.minutes
  PER_RECORD_EVENT_LIMIT = 100
  SOURCE = "link_old_jas_to_registrations"

  user = Setting.import_user or raise "Pick an import user in App settings (Default people) first."

  jas = Affiliation.jobs.where(event_registration_id: nil)
  jas = jas.where(created_at: ...CREATED_BEFORE) if CREATED_BEFORE
  jas = jas.includes(:person, :organization).order(:id).to_a

  # Every registration of these people with the org it links and when that link was made.
  links = EventRegistrationOrganization.joins(:event_registration)
    .where(event_registrations: { registrant_id: jas.map(&:person_id).uniq })
    .includes(event_registration: :event).to_a
    .group_by { |link| [ link.event_registration.registrant_id, link.organization_id ] }

  near = ->(a, b) { (a - b).abs <= WINDOW }

  buckets = Hash.new { |h, k| h[k] = [] }
  jas.each do |ja|
    candidates = links.fetch([ ja.person_id, ja.organization_id ], [])
    regs = candidates.select { |link| near.(link.event_registration.created_at, ja.created_at) || near.(link.created_at, ja.created_at) }
      .map(&:event_registration).uniq(&:id)
    bucket =
      case regs.size
      when 0 then :unmatched
      when 1 then :link
      else :several
      end
    buckets[bucket] << [ ja, regs ]
  end

  label = lambda do |ja, regs|
    "  JA #{ja.id} — person #{ja.person_id} #{ja.person&.name} · org #{ja.organization_id} #{ja.organization&.name} · " \
      "\"#{ja.title}\" · created #{ja.created_at.in_time_zone(Event::PROGRAM_ZONE).strftime('%Y-%m-%d %H:%M')}" +
      regs.map { |reg| "\n      reg #{reg.id} — #{reg.event&.title} (event #{reg.event_id}), registered #{reg.created_at.in_time_zone(Event::PROGRAM_ZONE).strftime('%Y-%m-%d %H:%M')}" }.join
  end

  per_record = buckets[:link].size <= PER_RECORD_EVENT_LIMIT
  linked = []
  failed = []
  unless DRY_RUN
    tracker = Ahoy::Tracker.new(user:)
    if per_record
      Current.user = user
      Current.source = SOURCE
    end
    begin
      ActiveRecord::Base.transaction do
        buckets[:link].each do |ja, (reg)|
          saved = Analytics::LifecycleBuffer.tagging(reason: "created_by_registration") do
            ja.update(event_registration_id: reg.id, updated_by_id: user.id)
          end
          saved ? linked << [ ja.id, reg.id ] : failed << [ ja, [ reg ] ]
        end
        unless per_record
          tracker.track("autochange.affiliation", source: SOURCE, reason: "created_by_registration",
                        change: "linked_to_registration", count: linked.size, links: linked)
        end
      end
      Analytics::LifecycleBuffer.flush_to(tracker)
    ensure
      Analytics::LifecycleBuffer.store.clear
      Current.reset
    end
  end

  # Printed in this order — the links last so they sit at the bottom of the console.
  titles = {
    unmatched: "Not matched — no registration within #{WINDOW.inspect} (left alone)",
    several: "Left alone — matches several registrations, staff pick",
    link: DRY_RUN ? "WILL LINK" : "Linked"
  }
  lines = [ "#{jas.size} unlinked JAs#{" created before #{CREATED_BEFORE.to_date}" if CREATED_BEFORE}." ]
  titles.each do |key, title|
    lines << "" << "#{title}: #{buckets[key].size}"
    next if key == :unmatched && !LIST_UNMATCHED

    buckets[key].each { |row| lines << label.(*row) }
  end
  if failed.any?
    lines << "" << "Failed to save: #{failed.size}"
    failed.each { |row| lines << label.(*row) }
  end
  lines << ""
  lines << "Audit: #{per_record ? 'one update.affiliation event per JA' : 'one autochange.affiliation summary event'}"
  lines << if DRY_RUN
    "#{buckets[:link].size} JAs would be linked — DRY RUN, nothing written. Set DRY_RUN = false and paste again."
  else
    "#{linked.size} JAs linked, credited to #{user.email}. Now run ja_start_dates_from_registration.rb."
  end
  puts lines
LINK_OLD_JAS
nil
