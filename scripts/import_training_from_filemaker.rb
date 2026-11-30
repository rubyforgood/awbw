# Records a FileMaker training in the portal the way March 2026 (TAC261) was (ADR-0012):
#
#   1. attendance — a "registered" registration FileMaker marks Attended becomes Attended,
#      every day box ticked and marked_attended_on set to the day they completed (D4). The
#      portal's own outcome is never overwritten.
#   2. organizations — an unlinked registration is linked when one organization is clear (D5).
#      Phase 3 adds the affiliations, so run them together.
#   3. affiliations — every linked registration gets its job and facilitator affiliations
#      through EventRegistrationServices::HydrateAffiliations (D6–D8).
#   4. scholarships — each award on the training's scholarship event becomes a scholarship on
#      the registration, on the funder's portal grant (D9a).
#
# Defaults to July 2026 (TAC262). Another training: pass its ids from ADR-0012's table.
# Dry run by default: does everything, prints it, rolls back.
#
#   bin/rails runner scripts/import_training_from_filemaker.rb
#   DRY_RUN=false bin/rails runner scripts/import_training_from_filemaker.rb
#   EVENT=19 FM_EVENT=E3977 FM_SCHOLARSHIP=E3979 bin/rails runner scripts/import_training_from_filemaker.rb
#
# Options:
#   PHASES=attendance,organizations,affiliations,scholarships   which to run (default: all)
#   GRANTS='{"jdi":3,"unfunded":null}'   funder → grant id, over the automatic match by grant name
#   OVERFLOW='{"21":25}'                 grant id → grant that takes what the first can't cover
#
# Scholarships are only written when every funder has a grant and every grant has room; the
# other phases still apply. Rerunning changes nothing.

require "json"

dry_run = ENV["DRY_RUN"] != "false"
phases = (ENV["PHASES"].presence || "attendance,organizations,affiliations,scholarships").split(",").map(&:strip)
event = Event.find(ENV.fetch("EVENT", 3))
fm_event_id = ENV.fetch("FM_EVENT", "E4026")
fm_scholarship_id = ENV.fetch("FM_SCHOLARSHIP", "E4031")
grant_overrides = JSON.parse(ENV["GRANTS"].presence || "{}")
overflow = JSON.parse(ENV["OVERFLOW"].presence || "{}").to_h { |from, to| [ from.to_i, to.to_i ] }

FREE_EMAIL_DOMAINS = %w[gmail.com yahoo.com hotmail.com outlook.com icloud.com aol.com comcast.net me.com live.com msn.com].freeze
GRANT_STOP_WORDS = %w[foundation scholarship scholarships legacy fund funding family the of and a an for in at to].freeze
Candidate = Struct.new(:organization, :fm_org_id, :fm_org_name, :source, :current, keyword_init: true)

import_user = Setting.import_user
abort "No import user chosen — pick one in admin Settings (Imports)." unless import_user

Current.user = import_user
tracker = Ahoy::Tracker.new(user: import_user)
money = ->(cents) { MoneyFormatter.dollars_from_cents(cents) }
say = ->(line = "") { puts line }

fm_rows = FmParticipant.find_by_data("EventID", fm_event_id).to_a
by_fm_id = fm_rows.index_by(&:fm_id)
by_participant = fm_rows.group_by { |row| row.data["ParticipantID"].to_s.strip }
fm_row_for = lambda do |registration|
  rows = registration.filemaker_codes.filter_map { |code| by_fm_id[code] }
  rows = registration.registrant.filemaker_codes.flat_map { |code| by_participant.fetch(code, []) } if rows.empty?
  rows.uniq(&:fm_id)
end
label = ->(registration) { "reg ##{registration.id} person ##{registration.registrant_id} #{registration.registrant&.full_name}" }

say.("#{event.title} (##{event.id}) · FileMaker #{fm_event_id}, scholarships #{fm_scholarship_id} · " \
     "#{fm_rows.size} FileMaker rows · #{dry_run ? 'DRY RUN' : 'APPLYING'} · phases: #{phases.join(', ')}")

ActiveRecord::Base.transaction(requires_new: true) do
  # --- 1. Attendance (D4) ---------------------------------------------------------------
  if phases.include?("attendance")
    Current.source = "import_training_attendance"
    marked = []
    look = []
    matched_fm_ids = []
    day_fields = EventRegistration::DAY_FIELDS.first(event.day_count)

    event.event_registrations.includes(:registrant).order(:id).each do |registration|
      rows = fm_row_for.(registration)
      matched_fm_ids.concat(rows.map(&:fm_id))
      attended = rows.one? && rows.first.data["Attended"].to_s.strip == "1"
      if rows.empty?
        look << "#{label.(registration)} — #{registration.status}, no FileMaker row"
      elsif rows.many?
        look << "#{label.(registration)} — #{rows.size} FileMaker rows: #{rows.map(&:fm_id).join(', ')}"
      elsif registration.status == "registered" && attended
        registration.update!({ "status" => "attended" }.merge(day_fields.index_with(true)))
        # Marking stamps today (#3096); record the day they completed instead (ADR-0012 D4).
        registration.update!(marked_attended_on: event.on_demand? ? registration.registered_on : (event.ends_on || event.starts_on))
        marked << registration
      elsif registration.status == "registered"
        look << "#{label.(registration)} — still registered; FileMaker: #{rows.first.data['Status']} #{rows.first.data['Notes']}".squish
      elsif attended && !registration.attended?
        look << "#{label.(registration)} — #{registration.status} in the portal, FileMaker says attended (portal kept)"
      end
    end
    fm_only = fm_rows.reject { |row| matched_fm_ids.include?(row.fm_id) }

    say.()
    say.("1. ATTENDANCE — marked attended: #{marked.size}")
    look.each { |line| say.("  for a look: #{line}") }
    fm_only.each { |row| say.("  FileMaker only: #{row.fm_id} #{row.data['Status']} #{row.data['Notes']}".squish) }
  end

  # --- 2. Organizations (D5) ------------------------------------------------------------
  if phases.include?("organizations")
    Current.source = "import_training_organizations"
    training_fm_ids = [ fm_event_id, fm_scholarship_id ].compact_blank
    normalize = ->(name) { name.to_s.squish.downcase }
    org_name_field = event.registration_form&.form_fields&.find_by(field_identifier: "organization_name")
    typed_names = if org_name_field
      FormAnswer.answered.joins(:form_submission)
        .where(form_field_id: org_name_field.id, form_submissions: { event_id: event.id })
        .order(:created_at).pluck("form_submissions.person_id", :submitted_answer).to_h
    else
      {}
    end

    fm_candidate = lambda do |fm_org_id, source, fm_org_text = nil|
      fm_org_id = fm_org_id.to_s.strip.presence
      next if fm_org_id.nil? && fm_org_text.blank?

      organizations = fm_org_id ? Organization.with_filemaker_code(fm_org_id).to_a : []
      fm_org_name = (fm_org_id && FmOrganization.find_by(fm_id: fm_org_id)&.data&.dig("OrgName")) || fm_org_text
      next Candidate.new(fm_org_id:, fm_org_name:, source:, current: true) if organizations.empty?

      organizations.map { |organization| Candidate.new(organization:, fm_org_id:, fm_org_name:, source:, current: true) }
    end

    candidates_for = lambda do |person|
      codes = person.filemaker_codes
      rows = []
      if codes.any?
        FmParticipant.find_by_data("EventID", training_fm_ids).find_by_data("ParticipantID", codes).each do |row|
          rows << fm_candidate.(row.data["OrgID"], "FileMaker training row", row.data["Organization"])
        end
        FmRolodex.where(fm_id: codes).each { |row| rows << fm_candidate.(row.data["OrgID"], "FileMaker contact record", row.data["Organization"]) }
        FmPeopleToOrganization.find_by_data("PersonID", codes).each { |row| rows << fm_candidate.(row.data["OrgID"], "FileMaker person-to-organization link") }
        FmPersonnel.find_by_data("PersonID", codes).each do |row|
          project = FmProject.find_by(fm_id: row.data["ProjectID"])
          rows << fm_candidate.(project&.data&.dig("OrgID"), "FileMaker personnel")
        end
        FmFormSubmission.find_by_data("RolodexID", codes).each { |row| rows << fm_candidate.(row.data["OrgID"], "FileMaker form") }
        FmPayment.find_by_data("RolodexID", codes).each { |row| rows << fm_candidate.(row.data["OrgID"], "FileMaker payment") }
      end
      person.affiliations.each do |affiliation|
        current = !affiliation.inactive? && (affiliation.end_date.nil? || affiliation.end_date >= Date.current)
        rows << Candidate.new(organization: affiliation.organization, source: "portal affiliation#{' (ended)' unless current}", current:)
      end
      domain = person.email.to_s.split("@").last.to_s.downcase
      if domain.present? && FREE_EMAIL_DOMAINS.exclude?(domain)
        Organization.where("LOWER(website_url) LIKE :web OR LOWER(email) LIKE :email", web: "%#{domain}%", email: "%@#{domain}").each do |organization|
          rows << Candidate.new(organization:, source: "portal org at email domain #{domain}", current: true)
        end
      end
      rows.flatten.compact
    end

    unlinked = event.event_registrations.active.organization_linking_status("unlinked", event)
      .includes(registrant: { affiliations: :organization }).to_a
    linked = []
    manual = []
    unlinked.each do |registration|
      person = registration.registrant
      candidates = candidates_for.(person)
      typed = typed_names[person.id]
      matched = candidates.select(&:organization)
      from_training = matched.select { |c| c.source == "FileMaker training row" }.map(&:organization).uniq
      by_typed = typed.present? ? matched.map(&:organization).uniq.select { |org| normalize.(org.name) == normalize.(typed) } : []
      current = matched.select(&:current).map(&:organization).uniq
      choice, reason = if from_training.one? then [ from_training.first, "FileMaker training row" ]
      elsif by_typed.one? then [ by_typed.first, "matches the name they typed" ]
      elsif current.one? then [ current.first, "only current candidate" ]
      end
      unless choice
        manual << [ registration, candidates, typed ]
        next
      end

      # Only the link: phase 3 adds the affiliations by ADR-0012's rules, where the link page
      # would mint a facilitator affiliation even for someone who didn't complete.
      registration.event_registration_organizations.find_or_create_by!(organization: choice)
      linked << [ registration, choice, reason ]
    end

    say.()
    say.("2. ORGANIZATIONS — #{unlinked.size} unlinked, linked #{linked.size}, for staff #{manual.size}")
    linked.each { |registration, org, reason| say.("  #{label.(registration)} → org ##{org.id} #{org.name} [#{reason}]") }
    manual.each do |registration, candidates, typed|
      say.("  for staff: #{label.(registration)}#{" (typed: #{typed})" if typed.present?}")
      candidates.group_by { |c| c.organization&.id || "fm:#{c.fm_org_id || c.fm_org_name}" }.each_value do |group|
        c = group.first
        name = c.organization ? "org ##{c.organization.id} #{c.organization.name}" : "no portal match: #{c.fm_org_name} (#{c.fm_org_id || 'no code'})"
        say.("    #{name} — #{group.map(&:source).uniq.join('; ')}")
      end
    end
  end

  # --- 3. Affiliations (D6–D8) ----------------------------------------------------------
  if phases.include?("affiliations")
    Current.source = "import_training_affiliations"
    title_for = lambda do |person, organization|
      codes = person.filemaker_codes
      org_codes = organization.filemaker_codes
      next [ nil, nil ] if codes.empty? || org_codes.empty?

      contact = FmRolodex.where(fm_id: codes).find { |row| org_codes.include?(row.data["OrgID"].to_s.strip) && row.data["Title"].present? }
      next [ contact.data["Title"], nil ] if contact

      link = FmPeopleToOrganization.find_by_data("PersonID", codes).find { |row| org_codes.include?(row.data["OrgID"].to_s.strip) && row.data["Title"].present? }
      link ? [ link.data["Title"], link.fm_id ] : [ nil, nil ]
    end

    changed = 0
    look = []
    event.event_registrations.includes(:registrant, :organizations).order(:id).each do |registration|
      registration.organizations.each do |organization|
        job_title, job_title_code = title_for.(registration.registrant, organization)
        result = EventRegistrationServices::HydrateAffiliations.call(registration:, organization:, job_title:, job_title_code:)
        changed += 1 if result.changes.any?
        result.changes.each { |change| say.("  #{label.(registration)} · #{organization.name}: #{change}") }
        result.for_a_look.each { |line| look << "#{label.(registration)} · #{organization.name}: #{line}" }
      end
    end
    say.()
    say.("3. AFFILIATIONS — registrations changed: #{changed}")
    look.each { |line| say.("  for a look: #{line}") }
  end

  # --- 4. Scholarships (D9a) ------------------------------------------------------------
  if phases.include?("scholarships")
    Current.source = "import_training_scholarships"
    tokens = ->(text) { text.to_s.downcase.gsub(/['’]/, "").gsub(/[^a-z0-9 ]/, " ").split - GRANT_STOP_WORDS }
    core = ->(text) { tokens.(text).grep_v(/\A\d+\z/) }
    funder_key = ->(text) { core.(text).join(" ") }
    training_on = event.starts_on || Date.current
    covers = lambda do |grant|
      if (range = grant.name.match(/(20\d\d)\s*\/\s*(20\d\d)/))
        (Date.new(range[1].to_i, 7, 1)..Date.new(range[2].to_i, 6, 30)).cover?(training_on)
      elsif (year = grant.name.match(/\b(20\d\d)\b/))
        year[1].to_i == training_on.year
      end
    end
    grants = Grant.all.to_a
    grant_for = lambda do |key|
      next grant_overrides[key] if grant_overrides.key?(key)
      next nil if key == "unfunded"

      wanted = key.split
      candidates = grants.select do |grant|
        have = core.(grant.name)
        initials = have.map { |word| word[0] }.join
        have.any? && ((have - wanted).empty? || (wanted - have).empty? || (wanted.one? && wanted.first.length <= 4 && initials.start_with?(wanted.first)))
      end
      closest = candidates.group_by { |grant| ((core.(grant.name) - wanted) + (wanted - core.(grant.name))).size }.min_by(&:first)&.last || []
      dated = closest.reject { |grant| covers.(grant) == false }
      closest = dated if dated.any?
      closest.one? ? closest.first.id : [ :unmapped, candidates ]
    end

    awards_by_participant = FmParticipant.find_by_data("EventID", fm_scholarship_id).to_a
      .group_by { |row| row.data["ParticipantID"].to_s.strip }
    cents = ->(text) { (text.to_s.delete(",").to_d * 100).round }
    plan = []
    skipped = []
    funder_names = {}

    event.event_registrations.includes(:registrant).order(:id).each do |registration|
      row = fm_row_for.(registration).first
      next unless row

      text = awards_by_participant.fetch(row.data["ParticipantID"].to_s.strip, [])
        .map { |r| [ r.data["Notes"], r.data["Status"] ].compact_blank.join(" ") }.compact_blank.join(" / ")
      next if text.blank? && !row.data["Notes"].to_s.match?(/scholarship granted/i)

      if registration.scholarships.exists?
        skipped << "#{label.(registration)} — already has a scholarship"
        next
      end
      awards = text.split("/").map(&:strip).compact_blank.filter_map do |segment|
        amount = segment[/\d[\d,]*(\.\d+)?/]
        [ cents.(amount), segment.gsub(/\$?\d[\d,]*(\.\d+)?|[\[\]$]/, " ").squish ] if amount
      end
      if awards.empty? && (granted = row.data["Notes"].to_s.match(/granted\s*\$*\s*([\d,]+)\s*\[?([^\]]*)\]?/i))
        awards = [ [ cents.(granted[1]), granted[2].presence || text ] ]
      end
      if awards.empty?
        skipped << "#{label.(registration)} — no amount in FileMaker: #{text.presence || row.data['Notes']}"
        next
      end

      room = registration.remaining_cost
      awards.each do |amount, funder|
        key = funder_key.(funder)
        funder_names[key] ||= funder
        capped = [ amount, room ].min
        room -= capped
        status = " [#{registration.status} in the portal]" unless registration.attended?
        plan << { registration:, amount: capped, asked: amount, key:, grant_id: grant_for.(key), text:, status: }
      end
    end

    rooms = {}
    plan = plan.flat_map do |award|
      grant_id = award[:grant_id]
      next [ award ] unless grant_id.is_a?(Integer) && overflow.key?(grant_id)

      rooms[grant_id] ||= Grant.find(grant_id).then { |g| g.amount_cents - g.scholarships.not_declined.sum(:amount_cents) }
      first = [ award[:amount], rooms[grant_id] ].min
      rooms[grant_id] -= first
      rest = award[:amount] - first
      [ (award.merge(amount: first, asked: first) if first.positive?),
        (award.merge(grant_id: overflow[grant_id], amount: rest, asked: rest, overflow: true) if rest.positive?) ].compact
    end

    unmapped = plan.select { |award| award[:grant_id].is_a?(Array) }.group_by { |award| award[:key] }
    over = []
    budget_lines = plan.reject { |award| award[:grant_id].nil? || award[:grant_id].is_a?(Array) }.group_by { |award| award[:grant_id] }.map do |grant_id, awards|
      grant = Grant.find(grant_id)
      room = grant.amount_cents - grant.scholarships.not_declined.sum(:amount_cents)
      total = awards.sum { |award| award[:amount] }
      over << grant_id if total > room
      "  grant ##{grant_id} #{grant.name}: #{money.(total)} planned, #{money.(room)} left — #{total > room ? "OVER by #{money.(total - room)}" : 'fits'}"
    end
    blocked = unmapped.any? || over.any?

    say.()
    say.("4. SCHOLARSHIPS — #{plan.size} award(s), #{money.(plan.sum { |award| award[:amount] })}#{' — NOT APPLIED, see below' if blocked}")
    say.("  funders → grants:")
    funder_names.each do |key, name|
      grant_id = plan.find { |award| award[:key] == key }&.dig(:grant_id)
      shown = case grant_id
      when Integer then "grant ##{grant_id} #{Grant.find(grant_id).name}"
      when nil then "no grant"
      else "UNMAPPED — candidates: #{grant_id.last.map { |g| "##{g.id} #{g.name}" }.join(', ').presence || 'none'}"
      end
      say.("    #{name.inspect} (#{key}) → #{shown}")
    end
    plan.each do |award|
      notes = [ (" (capped from #{money.(award[:asked])})" if award[:amount] < award[:asked]), (" (overflow)" if award[:overflow]) ].join
      grant = award[:grant_id].is_a?(Integer) ? "grant ##{award[:grant_id]}" : (award[:grant_id].nil? ? "no grant" : "UNMAPPED")
      say.("  #{label.(award[:registration])}#{award[:status]} — #{money.(award[:amount])}#{notes} · #{grant} · FileMaker: #{award[:text]}")
    end
    say.("  grant budgets:")
    budget_lines.each { |line| say.(line) }
    skipped.each { |line| say.("  skipped: #{line}") }
    if unmapped.any?
      say.("  Map these with GRANTS='{\"funder key\": grant id or null}': #{unmapped.keys.map(&:inspect).join(', ')}")
    end

    unless blocked
      plan.each do |award|
        next unless award[:amount].positive?

        scholarship = Scholarship.new(recipient: award[:registration].registrant, amount_cents: award[:amount],
                                      grant_id: award[:grant_id], agreement_response_status: "accepted",
                                      tasks_completed: event.ended?, created_by: import_user, updated_by: import_user)
        scholarship.build_allocation(allocatable: award[:registration], amount: award[:amount])
        scholarship.save!
        award[:registration].allocations.reset
      end
    end
  end

  Analytics::LifecycleBuffer.flush_to(tracker)
  raise ActiveRecord::Rollback if dry_run
ensure
  Analytics::LifecycleBuffer.store.clear
end

say.()
say.(dry_run ? "DRY RUN — rolled back, nothing written. Set DRY_RUN=false to apply." : "Done.")
