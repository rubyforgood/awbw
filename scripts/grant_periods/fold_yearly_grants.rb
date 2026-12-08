# One-off: fold grants that were really yearly rounds of one grant into a single
# grant. Each folded grant's periods (and their scholarships), comments, tags and
# history move onto the kept grant via ModelDeduper; its name and any terms that
# differ are kept in a comment on the kept grant before the emptied row goes. The
# kept grant takes the year-free name. Run after backfill_grant_periods.rb.
#
# Every change is logged in Ahoy (each deleted grant's destroy event keeps a snapshot of
# its attributes) and credited to the import user, or to the user whose email
# CREDIT_EMAIL names.
#
# Dry-run by default. Set DRY_RUN=false to write changes, in one transaction.
#   bin/rails runner scripts/grant_periods/fold_yearly_grants.rb
#   DRY_RUN=false CREDIT_EMAIL=you@example.org bin/rails runner scripts/grant_periods/fold_yearly_grants.rb

FOLDS = [
  { keep: 2, fold: [ 7 ], name: "Willmas Foundation" },
  { keep: 5, fold: [ 22 ], name: "Elisa Perlman" },
  { keep: 12, fold: [ 20 ], name: "Salser Scholarship" },
  { keep: 21, fold: [ 25 ], name: "Saltz Foundation" }
].freeze

GRANT_TERMS = %i[funder_display_name description eligibility_criteria tasks planned_giving in_memoriam].freeze

dry_run = ENV["DRY_RUN"] != "false"
user = ENV["CREDIT_EMAIL"].present? ? User.find_by!(email: ENV["CREDIT_EMAIL"]) : Setting.import_user
puts "Credited to #{user&.email || 'nobody'}"
logger = Logger.new($stdout, formatter: ->(_severity, _time, _progname, message) { "    #{message}\n" })
deduper = ModelDeduper.new(model_class: Grant, logger: logger, dry_run: false)

def folded_grant_note(other, differing)
  lines = [ "Grant #{other.id} \"#{other.name}\" was folded into this grant; its periods moved here." ]
  lines += differing.map { |attribute| "#{attribute.to_s.humanize}: #{other.public_send(attribute)}" }
  lines.join("\n")
end

def period_line(period)
  "#{period.label || 'no dates'}: #{MoneyFormatter.dollars_from_cents(period.amount_cents)}, " \
    "#{period.scholarships.size} scholarships (period #{period.id})"
end

skipped = []
folded = []

Current.set(user: user, source: "fold_yearly_grants") do
  ActiveRecord::Base.transaction do
    FOLDS.each do |fold|
      keep = Grant.includes(grant_periods: :scholarships).find_by(id: fold[:keep])
      others = Grant.includes(grant_periods: :scholarships).where(id: fold[:fold]).to_a
      group = [ keep, *others ].compact
      label = "#{fold[:name]} (keep #{fold[:keep]}, fold #{fold[:fold].join(', ')})"

      reason = if keep.nil? || others.size != fold[:fold].size
        "a grant id no longer exists"
      elsif group.map { |grant| [ grant.funder_type, grant.funder_id ] }.uniq.many?
        "the grants have different funders"
      elsif group.any? { |grant| grant.grant_periods.empty? }
        "a grant has no period yet — run backfill_grant_periods.rb first"
      elsif Grant.where(funder_type: keep.funder_type, funder_id: keep.funder_id)
                 .where.not(id: group.map(&:id)).where("LOWER(name) = ?", fold[:name].downcase).exists?
        "another grant from this funder is already named #{fold[:name]}"
      end
      if reason
        skipped << "#{label}: #{reason}"
        next
      end

      notes = {}
      puts "", label
      puts "  rename: #{keep.name.inspect} → #{fold[:name].inspect}"
      puts "  keeps grant #{keep.id}'s periods:"
      keep.grant_periods.each { |period| puts "    #{period_line(period)}" }
      others.each do |other|
        puts "  moves from grant #{other.id} (#{other.name.inspect}):"
        other.grant_periods.each { |period| puts "    #{period_line(period)}" }
        differing = GRANT_TERMS.select { |attribute| other.public_send(attribute).presence != keep.public_send(attribute).presence }
        notes[other.id] = folded_grant_note(other, differing)
        puts "    comment on grant #{keep.id}:"
        notes[other.id].each_line { |line| puts "      #{line.chomp}" }
      end
      next if dry_run

      others.each do |other|
        keep.comments.create!(topic: "Folded grant", body: notes[other.id], created_by: user, updated_by: user)
        deduper.merge(keep, other)
      end
      keep.update!(name: fold[:name])
      folded << { kept: keep.id, folded: others.to_h { |other| [ other.id, other.name ] }, name: fold[:name] }
    end

    if folded.any?
      Ahoy::Tracker.new(user: user).track(
        "autochange.grant", source: "fold_yearly_grants", change: "yearly_grants_folded", count: folded.size, folds: folded
      )
    end
  end
  Analytics::LifecycleBuffer.flush_to(Ahoy::Tracker.new(user: user))
end

if skipped.any?
  puts "", "Skipped:"
  skipped.each { |line| puts "  #{line}" }
end
puts(dry_run ? "\nDRY RUN — nothing written. Set DRY_RUN=false to execute." : "\nDone. Folded #{folded.size} grants.")
