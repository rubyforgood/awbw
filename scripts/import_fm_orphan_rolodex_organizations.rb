# One-off: give a portal organization to every FileMaker Rolodex card that names an
# organization but no person, when FileMaker registrations, payments, invoices, fundings or
# program sponsorships point at it and no portal person or organization carries its code yet.
# Without one, the registrations, payments and grants imports have nothing to attach those
# records to. Run before those imports; cards naming a person go through
# scripts/import_fm_orphan_rolodex_people.rb.
#
# Each card lands on the organization carrying its OrgID's code, else the one its
# Organization name means (OrganizationServices::NameMatcher), else a new one. Either way the
# organization takes the card's code, and fills a blank website or email from it.
#
# Logged as activity under the run's name, so the printed fm:undo_import command reverses it.
# Dry-run by default; DRY_RUN=false to write, SKIP=id,id to leave cards alone.
#
#   bin/rails runner scripts/import_fm_orphan_rolodex_organizations.rb

# ---- Settings ---------------------------------------------------------------
dry_run = ENV["DRY_RUN"] != "false"
skip_ids = ENV["SKIP"].to_s.split(",").map(&:strip).compact_blank.to_set
# Organization names that hold no organization: a card filed under one stays unplaced.
placeholder_name = /\A(n\/?a|none|unknown|anonymous|cash|cash donation|test)\z/i
# -----------------------------------------------------------------------------

import_user = Setting.import_user
abort "No import user chosen — pick one on /admin/settings (Default people)." unless import_user

references = {
  "registrations" => [ FmParticipant, "ParticipantID" ],
  "payments" => [ FmPayment, "RolodexID" ],
  "invoices" => [ FmInvoice, "RolodexID" ],
  "fundings" => [ FmFunding, "FunderID" ],
  "program sponsorships" => [ FmProgramSponsorship, "FunderID" ]
}
id_sql = ->(field) { Arel.sql("TRIM(JSON_UNQUOTE(JSON_EXTRACT(data, '$.#{field}')))") }
counts = references.transform_values { |model, field| model.group(id_sql[field]).count }
referenced_ids = counts.values.flat_map(&:keys).compact_blank.to_set - [ "null" ]

person_codes = FilemakerCodeIndex.new(Person)
organization_codes = FilemakerCodeIndex.new(Organization)
orphan_ids = referenced_ids.reject { |id| person_codes.include?(id) || organization_codes.include?(id) }

organization_card = lambda do |rolodex|
  data = rolodex.data
  first, last = data.values_at("FirstName", "LastName").map { |value| value.to_s.strip }
  nameless = first.blank? && last.blank?
  data["Organization"].to_s.strip.present? && (nameless || (rolodex.agency? && (first.blank? || last.blank?)))
end
cards = FmRolodex.where(fm_id: orphan_ids.to_a).order(:fm_id).select(&organization_card)

attached = lambda do |fm_id|
  counts.filter_map { |label, by_id| "#{by_id[fm_id]} #{label}" if by_id[fm_id].to_i.positive? }.join(", ")
end
registrant_names = FmParticipant.where("#{id_sql["ParticipantID"]} IN (?)", cards.map(&:fm_id).presence || [ "" ])
                                .pluck(id_sql["ParticipantID"], Arel.sql("NULLIF(JSON_UNQUOTE(JSON_EXTRACT(data, '$.Name')), 'null')"))
                                .group_by(&:first).transform_values { |rows| rows.map(&:last).compact_blank.uniq }

outcomes = {
  created: "Created",
  linked: "Linked to an existing organization",
  skipped: "Not imported — on the skip list",
  deleted: "Not imported — marked deleted in FileMaker",
  placeholder: "Not imported — the organization name is a placeholder",
  failed: "Not imported — the organization didn't save"
}
results = outcomes.keys.index_with { [] }
staff = StaffTranslation.new
name_matcher = OrganizationServices::NameMatcher.new
valid_email = ->(value) { value.to_s.strip.presence if value.to_s.strip.match?(URI::MailTo::EMAIL_REGEXP) }

place = lambda do |rolodex|
  data = rolodex.data
  name = data["Organization"].to_s.squish.truncate(255)
  label = "#{rolodex.fm_id} #{name} (#{attached[rolodex.fm_id]})"
  return [ :skipped, label ] if skip_ids.include?(rolodex.fm_id)
  return [ :deleted, label ] if FilemakerValues.flag?(data["Delete"])
  return [ :placeholder, label ] if name.match?(placeholder_name)

  carriers = organization_codes.records(data["OrgID"])
  organization = (carriers.first if carriers.one?) || name_matcher.call(name)&.organization || Organization.new(name:)
  outcome = organization.new_record? ? :created : :linked
  organization.filemaker_code = Organization.join_filemaker_codes(organization.filemaker_code, rolodex.fm_id)
  organization.website_url = data["WebSite"].to_s.strip.truncate(255).presence if organization.website_url.blank?
  organization.email = valid_email[data["EMail"]] if organization.email.blank?
  organization.created_by_id ||= staff.user_id_for(data["EnteredBy"]) || import_user.id
  organization.updated_by_id ||= staff.user_id_for(data["ModifiedBy"]) || import_user.id
  return [ :failed, "#{label}: #{organization.errors.full_messages.to_sentence}" ] unless organization.save

  organization_codes.add(rolodex.fm_id, organization.id)
  [ outcome, "#{label} → ##{organization.id} #{organization.name}" ]
end

run = "fm-import-orphan-organizations-#{Time.current.strftime("%Y%m%d%H%M%S")}"
tracker = Ahoy::Tracker.new
ActiveRecord::Base.transaction do
  Current.set(source: "import_fm_orphan_rolodex_organizations") do
    Analytics::LifecycleBuffer.tagging(import_run: run) do
      cards.each do |rolodex|
        outcome, line = place[rolodex]
        results[outcome] << line
      end
    end
    Analytics::LifecycleBuffer.flush_to(tracker)
  end
  raise ActiveRecord::Rollback if dry_run
end

puts "Run #{run}#{" (dry run)" if dry_run}"
puts "FileMaker cards with records attached and no portal person or organization: #{orphan_ids.size}"
puts "  naming an organization but no person (this script): #{cards.size}"
puts "  the rest go through scripts/import_fm_orphan_rolodex_people.rb"
outcomes.each do |outcome, heading|
  puts "\n#{heading}: #{results[outcome].size}"
  results[outcome].each { |line| puts "  #{line}" }
end

with_registrations = cards.select { |rolodex| counts["registrations"][rolodex.fm_id].to_i.positive? }
puts "\nCards with registrations — a registration needs a person, so the registrations import has to name one: #{with_registrations.size}"
with_registrations.each do |rolodex|
  names = registrant_names.fetch(rolodex.fm_id, [])
  puts "  #{rolodex.fm_id} #{rolodex.data["Organization"].to_s.squish}: #{names.any? ? names.join("; ") : "no registrant name on the registrations"}"
end

puts(dry_run ? "\nDRY RUN — rolled back, nothing written. Set DRY_RUN=false to write." : "\nDone. To reverse: DRY_RUN=false bin/rails fm:undo_import RUN=#{run}")
