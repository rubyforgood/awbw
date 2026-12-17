module AffiliationServices
  # ADR-0011 layer 5: folds each Facilitator affiliation layer 1 imported into the portal one it
  # duplicates — the same person, org and stretch. The portal row survives: its dates came from a
  # training or from staff, so it keeps them, fills only what it left blank, and gains the
  # FileMaker code. A portal start or end on the 1st is a month-only placeholder, so it matches
  # FileMaker's exact day in that month, which replaces it; ModelDeduper moves the imported row's comments onto it. Only one stretch folds
  # into another (ADR-0012 D7: an ended FA is facilitation history), so different stretches stay
  # apart, and a pair whose dates agree but whose open/ended state doesn't is listed for staff.
  #
  # Activity: its saves log nothing; the task logs one summary event pointing at its report.
  class DedupeImportedPersonnel
    include BatchTransaction

    OUTCOMES = %i[merged listed].freeze
    SAME_STRETCH_DAYS = 90

    attr_reader :results

    def initialize(progress: nil, dry_run: false)
      @progress = progress
      @dry_run = dry_run
      @results = OUTCOMES.index_with { [] }
    end

    def call
      read = 0
      Current.set(source: nil, user: nil) do
        pairs.each_slice(ImportPersonnel::BATCH_SIZE) do |slice|
          in_batch_transaction do
            ActiveRecord::Base.no_touching { slice.each { |person_id, organization_id| fold(person_id, organization_id) } }
          end
          read += slice.size
          @progress&.call(read)
        end
      end
      self
    end

    # Each person and org holding an imported affiliation beside a portal one.
    def pairs
      @pairs ||= imported_affiliations.joins("INNER JOIN affiliations portal ON portal.person_id = affiliations.person_id " \
                                "AND portal.organization_id = affiliations.organization_id")
        .where(portal: { id: kind.where.not(id: imported_affiliations.select(:id)).select(:id) })
        .distinct.pluck(:person_id, :organization_id)
    end

    private

    def kind = Affiliation.facilitators

    def imported_affiliations = kind.where("affiliations.filemaker_code REGEXP '(^|,)[[:space:]]*PS'")

    def archive_label = "FileMaker Personnel"

    def same_role?(_portal, _imported) = true

    def fold(person_id, organization_id)
      rows = kind.where(person_id:, organization_id:).includes(:comments).order(:id).to_a
      imported_ids = imported_affiliations.where(person_id:, organization_id:).pluck(:id).to_set
      imported, portal = rows.partition { |affiliation| imported_ids.include?(affiliation.id) }
      imported.each do |row|
        match = portal.find { |candidate| same_role?(candidate, row) && same_stretch?(candidate, row) }
        if match
          merge(row, into: match)
          portal.delete(match)
        elsif (other = portal.find { |candidate| same_role?(candidate, row) && dates_agree?(candidate, row) })
          @results[:listed] << "##{row.id} #{row.filemaker_code} vs ##{other.id}: same dates, but one is open and the other ended"
        end
      end
    end

    # The same stretch: dates that agree where both have them and the same open/ended state, or
    # an open portal row starting within 90 days of an open imported one (usually a training's).
    def same_stretch?(portal, imported)
      return false unless open?(portal) == open?(imported)
      return true if dates_agree?(portal, imported)

      open?(portal) && portal.start_date && imported.start_date &&
        (portal.start_date - imported.start_date).abs <= SAME_STRETCH_DAYS
    end

    def dates_agree?(portal, imported)
      start = merged_start(portal, imported)
      finish = merged_end(portal, imported)
      date_agrees?(portal.start_date, imported.start_date) && date_agrees?(portal.end_date, imported.end_date) &&
        (start.nil? || finish.nil? || start <= finish)
    end

    def date_agrees?(portal_date, imported_date)
      portal_date.nil? || imported_date.nil? || portal_date == imported_date || placeholder?(portal_date, imported_date)
    end

    def open?(affiliation)
      !affiliation.inactive? && (affiliation.end_date.nil? || affiliation.end_date >= Date.current)
    end

    def merge(imported, into:)
      carried = {
        filemaker_code: Affiliation.join_filemaker_codes(into.filemaker_code, imported.filemaker_code),
        start_date: merged_start(into, imported),
        end_date: merged_end(into, imported),
        organization_address_id: into.organization_address_id || imported.organization_address_id,
        primary_contact: into.primary_contact || imported.primary_contact,
        inactive_supplied: true
      }
      portal = into.slice(:start_date, :end_date)
      folded = folded_values(imported)
      deduper.merge(into, imported)
      into.reload.update!(carried)
      into.comments.create!(topic: PersonnelImportNote::COMMENT_TOPIC, body: "#{merge_note(imported, portal, into)} #{folded}")
      @results[:merged] << "##{imported.id} #{imported.filemaker_code} → ##{into.id}"
    end

    def merged_start(portal, imported)
      return imported.start_date if placeholder?(portal.start_date, imported.start_date)

      portal.start_date || imported.start_date
    end

    def merged_end(portal, imported)
      return imported.end_date if placeholder?(portal.end_date, imported.end_date)

      portal.end_date || imported.end_date
    end

    def placeholder?(portal_date, imported_date)
      portal_date&.day == 1 && imported_date&.beginning_of_month == portal_date
    end

    def merge_note(imported, portal, merged)
      folded = "#{archive_label} #{imported.filemaker_code} folded into this affiliation"
      moves = { "start" => :start_date, "end" => :end_date }.filter_map do |label, column|
        was = portal[column]
        "its #{label} moved from #{was.iso8601} to FileMaker's #{merged[column].iso8601}" if was && was != merged[column]
      end
      return "#{folded}; it keeps its own dates." if moves.empty?

      "#{folded}; #{moves.join(" and ")}."
    end

    def folded_values(imported)
      address = imported.organization_address
      values = [
        imported.start_date ? "start #{imported.start_date.iso8601}" : "no start",
        imported.end_date ? "end #{imported.end_date.iso8601}" : "no end",
        ("title #{imported.title}" if imported.title.present?),
        ("address #{address.name.squish} (address ##{address.id})" if address),
        ("primary contact" if imported.primary_contact),
        ("inactive" if imported.inactive)
      ]
      "The folded affiliation ##{imported.id} had #{values.compact.join(", ")}."
    end

    def deduper
      @deduper ||= ModelDeduper.new(model_class: Affiliation, logger: Logger.new(nil), dry_run: false)
    end
  end
end
