# One-off: give a portal person to every FileMaker Rolodex card naming a person (or nobody)
# when FileMaker registrations, payments, invoices, fundings or program sponsorships point at
# it and no portal person or organization carries its code yet. Without one, the
# registrations, payments and grants imports have nothing to attach those records to. Cards
# naming only an organization go through scripts/import_fm_orphan_rolodex_organizations.rb.
#
# Most of these cards hold one name, which fm:import_people skipped since a person needs
# both. The missing half comes from the Name the card's registrations, payments and invoices
# were filed under ("Darryl Smith" on a card holding just "Darryl"), when they all agree.
# Failing that, a card with an email takes FALLBACK_NAME for the missing half; one without
# is listed to fix by hand. Placeholder cards ("cash", "Anonymous") are left out — their
# payments fall back to the external payer.
#
# The named cards then go through PersonServices::ImportFromRolodex, exactly as
# fm:import_people reads them: linked to the person their name + email finds, else created
# with their addresses, phones and tags. Logged under the run's name, so the printed
# fm:undo_import_people command reverses it.
#
# Dry-run by default; DRY_RUN=false to write, SKIP=id,id to leave cards alone,
# FALLBACK_NAME="" to list every card no Name completes instead.
#
#   bin/rails runner scripts/import_fm_orphan_rolodex_people.rb

# ---- Settings ---------------------------------------------------------------
dry_run = ENV["DRY_RUN"] != "false"
skip_ids = ENV["SKIP"].to_s.split(",").map(&:strip).compact_blank.to_set
fallback_name = ENV.fetch("FALLBACK_NAME", "(unknown)").presence
placeholder_name = /\A(n\/?a|none|unknown|anonymous|anon|cash|check|cash donation|donation|donor|interns?|guest|test|paypal)\z/i
# -----------------------------------------------------------------------------

abort "No import user chosen — pick one on /admin/settings (Default people)." unless Setting.import_user

references = {
  "registrations" => [ FmParticipant, "ParticipantID" ],
  "payments" => [ FmPayment, "RolodexID" ],
  "invoices" => [ FmInvoice, "RolodexID" ],
  "fundings" => [ FmFunding, "FunderID" ],
  "program sponsorships" => [ FmProgramSponsorship, "FunderID" ]
}
# The tables whose rows carry the name they were filed under.
name_sources = { FmParticipant => "ParticipantID", FmPayment => "RolodexID", FmInvoice => "RolodexID" }
id_sql = ->(field) { Arel.sql("TRIM(JSON_UNQUOTE(JSON_EXTRACT(data, '$.#{field}')))") }
counts = references.transform_values { |model, field| model.group(id_sql[field]).count }
referenced_ids = counts.values.flat_map(&:keys).compact_blank.to_set - [ "null" ]

person_codes = FilemakerCodeIndex.new(Person)
organization_codes = FilemakerCodeIndex.new(Organization)
orphan_ids = referenced_ids.reject { |id| person_codes.include?(id) || organization_codes.include?(id) }
rolodexes = FmRolodex.where(fm_id: orphan_ids.to_a).order(:fm_id).to_a
no_card_ids = orphan_ids - rolodexes.map(&:fm_id)

name_parts = ->(data) { data.values_at("FirstName", "LastName").map { |value| Person.normalize_name(value).presence } }
organization_card = lambda do |rolodex|
  first, last = name_parts[rolodex.data]
  rolodex.data["Organization"].to_s.strip.present? && ((first.nil? && last.nil?) || (rolodex.agency? && (first.nil? || last.nil?)))
end
cards = rolodexes.reject(&organization_card)

filed_names = name_sources.flat_map do |model, field|
  model.where("#{id_sql[field]} IN (?)", cards.map(&:fm_id).presence || [ "" ])
       .pluck(id_sql[field], Arel.sql("NULLIF(JSON_UNQUOTE(JSON_EXTRACT(data, '$.Name')), 'null')"))
end
filed_names = filed_names.group_by(&:first).transform_values { |rows| rows.map(&:last).map(&:to_s).map(&:squish).compact_blank.uniq }

attached = lambda do |fm_id|
  counts.filter_map { |label, by_id| "#{by_id[fm_id]} #{label}" if by_id[fm_id].to_i.positive? }.join(", ")
end

# A Name we can split: two or more words, no digits, emails, commas ("Smith, Jo", "Jo Smith,
# LCSW") or couples ("Jo & Al Smith").
splittable = ->(name) { name.split if name.match?(/\A[^\d@,&\/]+\z/) && !name.match?(/\band\b/i) && name.split.size >= 2 }
complete = lambda do |first, last, names|
  words = names.filter_map(&splittable)
  candidates = if first
    words.filter_map { |parts| [ first, parts.drop(1).join(" ") ] if parts.first.casecmp?(first) }
  elsif last
    last_size = last.split.size
    words.filter_map { |parts| [ parts[0...-last_size].join(" "), last ] if parts.size > last_size && parts.last(last_size).join(" ").casecmp?(last) }
  else
    words.map { |parts| [ parts.first, parts.drop(1).join(" ") ] }
  end
  candidates.uniq { |pair| pair.map(&:downcase) }
end

# Who in the portal already holds the card's email and its one name — the person
# fm:import_people would have linked it to, had it held both.
portal_names = lambda do |first, last, email|
  return [] if email.blank? || (first.nil? && last.nil?)

  scope = Person.left_joins(:user).distinct
                .where("LOWER(people.email) = :email OR LOWER(people.email_2) = :email OR LOWER(users.email) = :email", email: email.downcase)
  scope = first ? scope.where("LOWER(people.first_name) = ?", first.downcase) : scope.where("LOWER(people.last_name) = ?", last.downcase)
  scope.pluck(:first_name, :last_name).uniq { |pair| pair.map(&:downcase) }
end

outcomes = {
  completed: "Completed from the Name its records were filed under",
  portal: "Completed from the portal person sharing its email and name",
  fallback: "Missing half filled with “#{fallback_name}” (the card has an email)",
  full: "Already held both names",
  needs_name: "Not imported — no name to complete it with; fix the card by hand",
  conflicting: "Not imported — its records were filed under different names",
  deleted: "Not imported — marked deleted in FileMaker",
  placeholder: "Not imported — a placeholder, not a person (payments fall back to the external payer)",
  skipped: "Not imported — on the skip list"
}
results = outcomes.keys.index_with { [] }

named = lambda do |rolodex, first, last|
  return [ :full, first, last ] if first && last

  candidates = complete[first, last, filed_names.fetch(rolodex.fm_id, [])]
  return [ :conflicting ] if candidates.many?
  return [ :completed, *candidates.sole ] if candidates.one?

  email = rolodex.data["EMail"].to_s[/[^\s,;<>]+@[^\s,;<>]+/]
  candidates = portal_names[first, last, email]
  return [ :portal, *candidates.sole ] if candidates.one?
  return [ :needs_name ] if (first.nil? && last.nil?) || email.nil? || fallback_name.nil?

  [ :fallback, first || fallback_name, last || fallback_name ]
end

ready = cards.filter_map do |rolodex|
  first, last = name_parts[rolodex.data]
  names = filed_names.fetch(rolodex.fm_id, [])
  label = "#{rolodex.fm_id} #{[ first, last ].compact.join(" ").presence || "(no name)"} (#{attached[rolodex.fm_id]})"
  label += " — filed as #{names.join("; ")}" if names.any? && (first.nil? || last.nil?)
  placeholder = [ first, last, "#{first} #{last}".squish ].compact.any? { |name| name.match?(placeholder_name) }
  outcome, first_name, last_name = if skip_ids.include?(rolodex.fm_id)
    [ :skipped ]
  elsif FilemakerValues.flag?(rolodex.data["Delete"])
    [ :deleted ]
  elsif placeholder
    [ :placeholder ]
  else
    named[rolodex, first, last]
  end
  results[outcome] << (first_name ? "#{label} → #{first_name} #{last_name}" : label)
  next unless first_name

  rolodex.data = rolodex.data.merge("FirstName" => first_name, "LastName" => last_name)
  rolodex
end

# ImportFromRolodex reads its scope in batches; these cards carry the names completed above,
# held in memory only, so the archive keeps what FileMaker recorded.
cards_in_memory = Class.new do
  def initialize(rows) = @rows = rows
  def find_in_batches(batch_size:, &) = @rows.each_slice(batch_size, &)
end

run = "fm-import-orphan-people-#{Time.current.strftime("%Y%m%d%H%M%S")}"
import = nil
Current.set(source: "import_fm_orphan_rolodex_people") do
  ActiveRecord::Base.transaction do
    import = PersonServices::ImportFromRolodex.new(scope: cards_in_memory.new(ready), run:).call
    raise ActiveRecord::Rollback if dry_run
  end
end

puts "Run #{run}#{" (dry run)" if dry_run}"
puts "FileMaker IDs with records attached and no portal person or organization: #{orphan_ids.size}"
puts "  no Rolodex card at all (a typo or a name typed into the ID field): #{no_card_ids.size}"
puts "  naming only an organization (scripts/import_fm_orphan_rolodex_organizations.rb): #{rolodexes.size - cards.size}"
puts "  the rest (this script): #{cards.size}"
outcomes.each do |outcome, heading|
  puts "\n#{heading}: #{results[outcome].size}"
  results[outcome].each { |line| puts "  #{line}" }
end
puts "\nIDs with no Rolodex card: #{no_card_ids.sort.map { |id| "#{id} (#{attached[id]})" }.join(", ")}" if no_card_ids.any?

puts "\nImport (PersonServices::ImportFromRolodex):"
import.results.each do |outcome, lines|
  puts "  #{outcome.to_s.humanize}: #{lines.size}"
  lines.each { |line| puts "    #{line}" } unless outcome == :already_imported
end
if import.differences.any?
  puts "\nKept the portal's value where FileMaker differs (also a comment on each person):"
  import.differences.each { |line| puts "  #{line}" }
end

puts(dry_run ? "\nDRY RUN — rolled back, nothing written. Set DRY_RUN=false to write." : "\nDone. To reverse: DRY_RUN=false bin/rails fm:undo_import_people RUN=#{run}")
