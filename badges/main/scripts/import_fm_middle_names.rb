# One-off: fill people's blank middle name from the FileMaker Rolodex rows their codes
# point to, a bare initial given its period ("A" → "A."). Left as is and listed: rows that
# disagree, a person already holding a different middle name, a nickname staff typed into
# MiddleName ("(Liz)"), a value already in their first name, other first name,
# pronunciation, or last name, and rows on the skip list.
#
# Each fill saves as an edit by the actor, so every person gets an update.person activity
# entry under their login, plus one summary event.
#
# Dry-run by default; lists every person in each outcome. Edit the settings below, or
# override them with env vars when run with bin/rails runner (DRY_RUN=false, ACTOR_EMAIL=…,
# SKIP=a,b). Also pasteable into a Rails console.
#
#   bin/rails runner scripts/import_fm_middle_names.rb

# ---- Settings ---------------------------------------------------------------
dry_run = ENV["DRY_RUN"] != "false"
# The login the changes are credited to; required to write.
actor_email = ENV["ACTOR_EMAIL"]
# FileMaker Rolodex IDs to leave as is: a placeholder, two surname particles fixed by hand,
# and a business name split across the name fields.
skip_ids = (ENV["SKIP"]&.split(",")&.map(&:strip) || %w[17306 34815 17677 17986]).to_set
# -----------------------------------------------------------------------------

actor = actor_email.presence && User.find_by!(email: actor_email)
raise "Set actor_email to the login these changes are credited to." if !dry_run && actor.nil?

outcomes = {
  filled: "Filled",
  already_set: "Already set",
  kept: "Not applied — person already has a different middle name",
  conflicting: "Not applied — FileMaker rows disagree",
  nickname: "Not applied — FileMaker holds a nickname, not a middle name",
  other_name_field: "Not applied — already their first name, other first name, or pronunciation",
  in_last_name: "Not applied — already part of their last name",
  skipped: "Not applied — on the skip list",
  failed: "Not applied — the person didn't save"
}
results = outcomes.keys.index_with { [] }

nickname_marks = /[()"“”]/
# Single quotes or backticks mark a nickname only as a pair around the whole value ('Liz');
# a lone one is an okina or apostrophe that belongs to the name (Ka`iulani, O'Neil).
wrapped_nickname = /\A\s*[`'‘].+[`'’]\s*\z/
tidy = lambda do |name|
  name = Person.normalize_name(name)
  name&.match?(/\A\p{L}\z/) ? "#{name}." : name
end
quoted = ->(names) { names.map { |name| "“#{name}”" }.to_sentence }

middle_names = FmRolodex.where("JSON_TYPE(JSON_EXTRACT(data, '$.MiddleName')) = 'STRING'")
                        .pluck(:fm_id, Arel.sql("JSON_UNQUOTE(JSON_EXTRACT(data, '$.MiddleName'))"))
                        .to_h { |fm_id, name| [ fm_id, tidy[name] ] }
                        .select { |_fm_id, name| name.match?(/\p{L}/) }

outcome_for = lambda do |person|
  codes = person.filemaker_codes.select { |code| middle_names.key?(code) }
  return if codes.empty?

  label = "##{person.id} #{person.full_name} (#{person.filemaker_code})"
  return [ :skipped, label ] if codes.any? { |code| skip_ids.include?(code) }

  names = codes.map { |code| middle_names[code] }.uniq(&:downcase)
  nicknames, names = names.partition { |name| name.match?(nickname_marks) || name.match?(wrapped_nickname) }
  return [ :nickname, "#{label}: FileMaker has #{quoted[nicknames]}" ] if names.empty?

  held, names = names.partition do |name|
    [ person.first_name, person.legal_first_name, person.pronunciation ].any? { |value| value.to_s.squish.casecmp?(name) }
  end
  return [ :other_name_field, "#{label}: FileMaker's #{quoted[held]} is already their first name, other first name, or pronunciation" ] if names.empty?

  in_last, names = names.partition { |name| " #{person.last_name.to_s.squish.downcase} ".include?(" #{name.squish.downcase} ") }
  return [ :in_last_name, "#{label}: FileMaker's #{quoted[in_last]} is already in “#{person.last_name}”" ] if names.empty?
  return [ :conflicting, "#{label}: FileMaker has #{quoted[names]}" ] if names.many?

  name = names.sole
  return [ :already_set, label ] if person.middle_name.to_s.casecmp?(name)
  return [ :kept, "#{label}: kept “#{person.middle_name}”, FileMaker has “#{name}”" ] if person.middle_name.present?
  return [ :filled, "#{label} → “#{name}”" ] if dry_run || person.update(middle_name: name.truncate(255))

  [ :failed, "#{label}: #{person.errors.full_messages.to_sentence}" ]
end

puts "Crediting changes to #{actor.email}" if actor
tracker = Ahoy::Tracker.new(user: actor)
Current.set(user: actor, source: "import_fm_middle_names") do
  Person.with_code_in_archive(FmRolodex).find_each do |person|
    outcome, line = outcome_for[person]
    results[outcome] << line if outcome
  end
  Analytics::LifecycleBuffer.flush_to(tracker) unless dry_run
end
tracker.track("backfill.person_middle_name", results.transform_values(&:size)) unless dry_run

outcomes.each do |outcome, heading|
  puts "\n#{heading}: #{results[outcome].size}"
  results[outcome].each { |line| puts "  #{line}" } unless outcome == :already_set
end
puts(dry_run ? "\nDRY RUN — nothing written. Set DRY_RUN=false to write." : "\nDone.")
