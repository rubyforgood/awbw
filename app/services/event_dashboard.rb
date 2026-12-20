class EventDashboard
  # scholarship_funder: when set, every scholarship figure (funded/unfunded cents
  # and counts, totals, recipients) is scoped to grants that funder gave — for the
  # funder-filtered scholarship report. Attendance/registration figures are
  # unaffected. Default nil = every scholarship, as before.
  def initialize(event, scholarship_funder: nil)
    @event = event
    @scholarship_funder = scholarship_funder
  end

  attr_reader :event

  def registrant_count
    active_registration_ids.size
  end

  # Cancelled / no-show registrations.
  def inactive_registration_count
    event.event_registrations.where(status: EventRegistration::INACTIVE_STATUSES).count
  end

  # Active registrations with no organization linked (via
  # EventRegistrationOrganization) — flags registrants still needing an
  # organization linked, mirroring the "Unlinked" registrants filter.
  def unlinked_registration_count
    @unlinked_registration_count ||= active_registrations.where.not(id: linked_registration_ids).count
  end

  # Registrations still "registered" after the event ended — attendance never
  # recorded. Before it ends, "registered" is expected, so no flag.
  def unreconciled_registration_count
    return 0 unless event.ended?

    registration_status_counts.fetch("registered", 0)
  end

  # Registrant (Person) ids behind the inactive (cancelled / no-show)
  # registrations — for drilling into the matching manage list.
  def inactive_registrant_ids
    @inactive_registrant_ids ||= event.event_registrations
      .where(status: EventRegistration::INACTIVE_STATUSES)
      .distinct
      .pluck(:registrant_id)
  end

  # Active registrants as Person records, ordered by display name.
  def registrants
    @registrants ||= people_sorted(registrant_ids)
  end

  # --- Attendance ------------------------------------------------------------
  # Attendance outcomes are recorded per registration (see
  # EventRegistration#status). Before the event happens everyone is still
  # "registered", so there's nothing meaningful to show until an outcome lands.

  # Every registration status for this event, counted in one query.
  def registration_status_counts
    @registration_status_counts ||= EventRegistration.status_counts_by_event([ event.id ]).fetch(event.id, {})
  end

  # Count of registrations with one outcome (EventRegistration::OUTCOME_LABELS); each
  # registration counts under exactly one.
  def attendance_count_for(outcome)
    registrant_ids_by_outcome.fetch(outcome.to_s, []).size
  end

  # Partial attendances still on this event's roster.
  def active_partial_count
    registration_status_counts.fetch("incomplete_attendance", 0)
  end

  def attended_count
    attendance_count_for("attended")
  end

  # Active registrations per month they signed up — { first of month => count }.
  def registrations_by_month
    @registrations_by_month ||= counts_by_month(active_registration_sign_ups.map { |_id, created_at| program_day(created_at) })
  end

  # On-demand runs all year, so its completions are counted by the month each was
  # marked attended.
  def completions_by_month
    @completions_by_month ||= counts_by_month(
      event.event_registrations.attended.pluck(:marked_attended_on, :created_at)
        .map { |marked_on, created_at| EventRegistration.day_marked_attended(marked_on, created_at) }
    )
  end

  # No-shows who haven't transferred to another event.
  def untransferred_no_show_count
    registration_status_counts.fetch("no_show", 0)
  end

  # Registrations transferred in from another event. FK-backed (an incoming reg
  # keeps its own real status), so it's counted via the transfer link rather than
  # the status column — parallel to the status rows in the attendance breakdown.
  def transferred_in_count
    transferred_in_registrant_ids.size
  end

  # The event each transferred-in registrant came from, keyed by Person id — the
  # recipient card's "Transferred in from" marker.
  def transferred_in_source_event_by_registrant
    @transferred_in_source_event_by_registrant ||= active_registrations.transferred_in
      .includes(transferred_from_registration: :event)
      .to_h { |registration| [ registration.registrant_id, registration.transferred_from_registration.event ] }
  end

  # Scholarship applicants and recipients who transferred out, name-sorted — listed
  # on the recipients page but counted at the event they moved to.
  def transferred_out_scholarship_registrations
    @transferred_out_scholarship_registrations ||= event.event_registrations
      .where(status: "transferred_out")
      .includes(:registrant, :scholarships, transferred_to_registration: :event, returned_to_registration: :event)
      .select { |registration| registration.scholarship_requested? || registration.scholarships.any? }
      .sort_by { |registration| registration.registrant.name }
  end

  def transferred_in_registrants
    people_sorted(transferred_in_registrant_ids)
  end

  # Everyone who transferred out, whatever their outcome here.
  def transferred_out_count
    registration_status_counts.fetch("transferred_out", 0)
  end

  def transferred_out_registrants
    people_sorted(event.event_registrations.where(status: "transferred_out").pluck(:registrant_id))
  end

  # Everyone expected (#expected_attendee_count) with an attendance outcome on
  # record (attended / incomplete / no-show).
  def attendance_outcome_count
    attended_count + active_partial_count + untransferred_no_show_count
  end

  # Everyone expected at the event: active registrants (see #registrant_count)
  # plus recorded no-shows. Cancellations and transfers out withdrew, so they're
  # excluded. This is the denominator for the attendance rate.
  def expected_attendee_count
    registrant_count + untransferred_no_show_count
  end

  # True once any attendance outcome has been recorded.
  def attendance_recorded?
    attendance_outcome_count.positive?
  end

  # Fraction (0.0–1.0) of everyone expected who fully attended, or nil when no
  # outcome has been recorded yet. Only a full attendance counts in the
  # numerator; the denominator is every registrant (#expected_attendee_count),
  # so no-shows and not-yet-recorded registrants both pull the rate down.
  def attendance_rate
    return nil unless attendance_recorded?
    return nil if expected_attendee_count.zero?
    attended_count.fdiv(expected_attendee_count)
  end

  # Registrants (Person records, name-sorted) with the given attendance
  # outcome(s), for drilling into an attendance row's list.
  def attendance_registrants(*outcomes)
    ids = outcomes.flat_map { |outcome| registrant_ids_by_outcome.fetch(outcome, []) }
    people_sorted(ids)
  end

  def scholarship_total_cents
    money_scholarships.sum(:amount_cents)
  end

  # Scholarship dollars drawn from an EXTERNAL funder/grant — money a grant pays
  # toward registration cost, so it counts as revenue. Paired with
  # unfunded_scholarship_cents, these sum to scholarship_total_cents.
  def funded_scholarship_cents
    funded_scholarships.sum(:amount_cents)
  end

  # Scholarship dollars the org comps from its own pocket: awards with no grant,
  # plus awards from a grant the org (AWBW) self-funded — that's subsidy,
  # not external funding.
  def unfunded_scholarship_cents
    unfunded_scholarships.sum(:amount_cents)
  end

  # Number of scholarship awards, split the same way as the dollar figures.
  # Together these sum to the event's total scholarship award count.
  def funded_scholarship_count
    funded_scholarships.count
  end

  def unfunded_scholarship_count
    unfunded_scholarships.count
  end

  def scholarship_recipient_count
    scholarship_recipient_ids.size
  end

  # This event's registrants grouped by their location's city, with the
  # scholarship-recipient count per city — the shared "Registrants by city"
  # breakdown on the background and recipients pages.
  def registrant_city_breakdown
    @registrant_city_breakdown ||= RegistrantCityBreakdown.new(
      city_registrant_pairs: locations.rows.map { |row| [ row.city_label, row.registrant_id ] },
      scholarship_recipient_ids: scholarship_recipient_ids
    )
  end

  # Field identifiers for the scholarship-application questions, wherever they
  # are asked (the scholarship section can live on the registration form, the
  # standalone scholarship form, or both).
  SCHOLARSHIP_ANSWER_IDENTIFIERS = FormBuilderService::SECTION_FIELD_IDENTIFIERS[:scholarship].freeze

  # Professional-info answers shown in each recipient's header. The view falls
  # back to the person's profile (sectors / age-range tags) when these aren't on
  # file as form answers. Sector answers are normalized under the "sector" key
  # (see #header_answers_by_applicant) so the view reads one key regardless of
  # which sector field identifier the answer was stored under.
  HEADER_ANSWER_IDENTIFIERS = (FormField::ADDITIONAL_SECTOR_FIELD_IDENTIFIERS + FormField::PRIMARY_AGE_GROUP_FIELD_IDENTIFIERS).freeze

  # The key sector answers are filed under in the per-applicant header hash.
  HEADER_SECTOR_KEY = "sector".freeze

  # Active registrants who requested a scholarship for this event, as Person
  # records sorted by display name. Sectors, age-range tags, and affiliations are
  # preloaded for the recipients page header; their application answers appear
  # below it.
  # Person ids of this event's scholarship recipients — the lightweight id list
  # behind #scholarship_applicants (no includes/sort), for scoping the recipients
  # charts frame, which only needs their ids. Public: the controller calls it.
  # Includes registrants transferred in with an award on their source reg. (#1944)
  def scholarship_applicant_ids
    @scholarship_applicant_ids ||= (
      active_registrations.where(scholarship_requested: true).pluck(:registrant_id) +
      recognized_scholarships.map(&:recipient_id)
    ).uniq
  end

  def scholarship_applicants
    @scholarship_applicants ||= Person
      .where(id: scholarship_applicant_ids)
      .includes(:sectors, { categories: :category_type },
                { categorizable_items: { category: :category_type } },
                { affiliations: :organization })
      .sort_by(&:name)
  end

  # Label for the "no scholarship record yet" bucket in the funder grouping —
  # applicants who requested a scholarship but haven't been awarded one.
  FUNDER_NONE_LABEL = "No scholarship yet".freeze

  # Label for scholarships awarded without a parent grant (comped directly).
  FUNDER_UNFUNDED_LABEL = "Unfunded".freeze

  # One funder bucket for the recipients page "group by funder" view: the funder
  # name, the funder record behind it (an Organization or Person — nil for the
  # unfunded / no-scholarship buckets), that funder's "City, State", and the
  # applicants in the bucket.
  FunderGroup = Struct.new(:name, :funder, :location, :people, keyword_init: true) do
    def count = people.size
  end

  # Scholarship applicants bucketed by their scholarship's funder (the grant's
  # funder), as ordered FunderGroups — alphabetical by funder with the "Unfunded"
  # and "No scholarship yet" buckets pinned last. Grants from the same funder
  # share a bucket. People within a group keep #scholarship_applicants'
  # display-name order.
  def scholarship_applicants_by_funder
    @scholarship_applicants_by_funder ||= scholarship_applicants
      .group_by { |person| funder_key_for(person) }
      .map { |_key, people| build_applicant_funder_group(people) }
      .sort_by { |group| funder_group_sort_key(group.name) }
  end

  # Scholarship-application answers for this event's applicants, keyed by Person
  # id and de-duplicated to one answer per question. The scholarship section may
  # be captured on the registration submission (registered with scholarship
  # requested), a separate scholarship submission, or both, so this gathers by
  # field identifier across every form submission the registrant made for this
  # event — surfacing the answers wherever they live.
  def scholarship_answers_by_applicant
    @scholarship_answers_by_applicant ||= applicant_answers_for(SCHOLARSHIP_ANSWER_IDENTIFIERS)
      .transform_values { |answers| dedupe_answers(answers) }
  end

  # Sector / primary_age_group answers for the recipients page header, keyed by
  # Person id then by header key (one answer each). Sector answers (whichever
  # sector field identifier they used) are filed under HEADER_SECTOR_KEY so the
  # view reads a single, stable key. Same cross-submission gathering as
  # scholarship_answers_by_applicant.
  def header_answers_by_applicant
    @header_answers_by_applicant ||= applicant_answers_for(HEADER_ANSWER_IDENTIFIERS)
      .transform_values { |answers| answers.index_by { |answer| header_answer_key(answer.form_field&.field_identifier) } }
  end

  # Normalizes a header answer's field identifier to its lookup key: every sector
  # field collapses to HEADER_SECTOR_KEY; other identifiers pass through.
  def header_answer_key(identifier)
    identifier.in?(FormField::SECTOR_FIELD_IDENTIFIERS) ? HEADER_SECTOR_KEY : identifier
  end

  # A "shout out": a registrant the admin opted in (shoutout on their
  # registration) paired with the shout-out text from their profile and their
  # affiliated organization (if any), for the recognition block on the
  # recipients page.
  Shoutout = Struct.new(:recipient, :organization, :text, :sector, :age_group, keyword_init: true)

  # Shout outs for the recipients page: each active registrant the admin flagged
  # for a shout-out who also has shout-out text on their profile, paired with that
  # text, their first still-standing affiliated organization (if any), and their
  # primary sector / age group (from their profile) for the parenthetical after
  # their name. "Still standing" is judged on the dates as well as the cached flag,
  # and keeps a not-yet-started affiliation — a registrant here to be trained is
  # credited to the org they're about to facilitate for.
  # Flagged registrants with blank shout-out text are omitted; org/sector/age are optional.
  def shoutouts
    @shoutouts ||= shoutout_registrants.filter_map do |person|
      text = person.shoutout_text.to_s.strip.presence
      next unless text
      organization = person.affiliations.reject(&:inactive_on?).filter_map(&:organization).first
      Shoutout.new(
        recipient: person,
        organization: organization,
        text: text,
        sector: primary_sector_name_for(person),
        age_group: age_group_text_for(person)
      )
    end
  end

  # Every award per recipient, keyed by Person id, oldest first — a transferred-in
  # recipient's original award plus any added after the transfer.
  def scholarships_by_recipient
    @scholarships_by_recipient ||= (all_scholarships.includes(grant: :funder).to_a + transferred_in_source_scholarships)
      .sort_by { |award| [ award.created_at, award.id ] }
      .group_by(&:recipient_id)
  end

  # One award per recipient — lets the roster decide whether to flag a registrant
  # as a scholarship recipient. The oldest live award wins, so a re-award isn't
  # hidden behind the decline it replaced.
  def scholarship_by_recipient
    @scholarship_by_recipient ||= scholarships_by_recipient
      .transform_values { |awards| awards.reject(&:agreement_declined?).first || awards.first }
  end

  # Active registration slug per registrant (Person id) — a stable, non-db
  # participant identifier used to anchor a registrant's entry on the recipients
  # page and to link to it from the roster. One active registration per event.
  def registration_slug_by_registrant
    @registration_slug_by_registrant ||= active_registrations.pluck(:registrant_id, :slug).to_h
  end

  # Active registration id per registrant (Person id) — links a recipient's
  # shout-out row on the recipients page to their registration edit form, where
  # the shout-out flag and text are set. One active registration per event.
  def registration_id_by_registrant
    @registration_id_by_registrant ||= active_registrations.pluck(:registrant_id, :id).to_h
  end

  # The [ event, participant slug ] a registrant's scholarship icon links to: this
  # event's recipients page, anchored to their entry. The shared roster partial
  # reads this so the same column works on the cross-event training-attendees
  # index (see AttendeesRoster#scholarship_link_target).
  def scholarship_link_target(person)
    [ event, registration_slug_by_registrant[person.id] ]
  end

  # The registration a registrant's roster row links to: their active registration
  # for this event. The shared roster partial reads this so the same row link works
  # on the cross-event attendees index (see AttendeesRoster).
  def registration_link_target(person)
    registration_by_registrant[person.id]
  end

  def registration_by_registrant
    @registration_by_registrant ||= active_registrations.index_by(&:registrant_id)
  end

  def scholarship_registrants
    @scholarship_registrants ||= people_sorted(scholarship_recipient_ids)
  end

  # Everyone behind the scholarship dollars, which can include a transferred-out
  # recipient who isn't a #scholarship_registrants person here.
  def money_scholarship_registrants
    @money_scholarship_registrants ||= people_sorted(money_scholarships.distinct.pluck(:recipient_id))
  end

  def scholarship_amounts_by_recipient
    @scholarship_amounts_by_recipient ||= money_scholarships.group(:recipient_id).sum(:amount_cents)
  end

  # Funded / unfunded scholarship dollars per recipient (Person id => cents) — the
  # per-person split behind funded_scholarship_cents / unfunded_scholarship_cents.
  # Recipients with no award in that split are absent, so a recipient can appear in
  # one map, both, or neither.
  def funded_scholarship_cents_by_recipient
    @funded_scholarship_cents_by_recipient ||= funded_scholarships.group(:recipient_id).sum(:amount_cents)
  end

  def unfunded_scholarship_cents_by_recipient
    @unfunded_scholarship_cents_by_recipient ||= unfunded_scholarships.group(:recipient_id).sum(:amount_cents)
  end

  # Scholarship recipients (Person records, name-sorted) with a funded / unfunded
  # award — the people behind each split, for the scholarship report row's expander.
  # Both reuse the recipients already loaded by #money_scholarship_registrants, so
  # the split adds no extra Person query.
  def funded_scholarship_recipients
    @funded_scholarship_recipients ||= recipients_for(funded_scholarship_cents_by_recipient.keys)
  end

  def unfunded_scholarship_recipients
    @unfunded_scholarship_recipients ||= recipients_for(unfunded_scholarship_cents_by_recipient.keys)
  end

  # Per-registrant payment-sourced cents received, keyed by Person id. Aggregates
  # across a person's registrations; sums to received_cents.
  def registration_paid_by_registrant
    @registration_paid_by_registrant ||= registration_allocations
      .where(source_type: "Payment")
      .group(:allocatable_id)
      .sum(:amount)
      .each_with_object(Hash.new(0)) do |(registration_id, cents), map|
        registrant_id = registrant_id_by_registration[registration_id]
        map[registrant_id] += cents if registrant_id
      end
  end

  # Per-registrant cents still owed after payments and scholarships, keyed by
  # Person id. Aggregates across a person's registrations; sums to outstanding_cents.
  def registration_due_by_registrant
    @registration_due_by_registrant ||= due_cents_by_registration.each_with_object(Hash.new(0)) do |(id, due), map|
      next if due.zero?
      registrant_id = registrant_id_by_registration[id]
      map[registrant_id] += due if registrant_id
    end
  end

  # Real money allocated to this event's registrations from payments, wherever the
  # registrant ended up: money counts at the event of the reg it sits on.
  def received_cents
    registration_allocations.where(source_type: "Payment").sum(:amount)
  end

  # Still owed across active registrations, after payments and scholarships. A
  # transfer's balance is owed here, at the event they attend, not at the one they left.
  def outstanding_cents
    due_cents_by_registration.values.sum
  end

  # Registration-fee subtotal: money received plus money still owed. This is the
  # cash side of registration fees (it excludes scholarship-covered cost), so it
  # reconciles with the Paid + Due breakdown and the grand-total equation.
  def registration_subtotal_cents
    received_cents + outstanding_cents
  end

  def grand_total_cents
    registration_subtotal_cents + scholarship_total_cents + cont_ed_total_cents + unallocated_bulk_payment_cents
  end

  # Money received through this event's bulk payment submissions that hasn't been
  # allocated to a registration yet — cash on hand still waiting to be applied.
  def unallocated_bulk_payment_cents
    bulk_payments.sum(:amount_cents_remaining)
  end

  # Cash actually collected from registrants: registration payments received plus
  # continuing-education fees paid. Excludes scholarships, which are awarded, not
  # collected. With due_cents this sums to monies_made_cents.
  def collected_cents
    received_cents + cont_ed_paid_cents
  end

  # Money still owed across registration fees and continuing-education fees.
  def due_cents
    outstanding_cents + cont_ed_outstanding_cents
  end

  # Fee revenue the org earns: registration fees plus continuing-education fees,
  # paid or not (collected + due). Excludes scholarship-covered cost, which isn't
  # money made.
  def monies_made_cents
    registration_subtotal_cents + cont_ed_total_cents
  end

  def paid_count
    paid_registration_ids.size
  end

  def unpaid_count
    unpaid_registration_ids.size
  end

  # Registrants whose cost is fully covered (payments and/or completed
  # scholarships) vs those still owing.
  def paid_registrants
    @paid_registrants ||= people_sorted(registrants_for(paid_registration_ids))
  end

  def unpaid_registrants
    @unpaid_registrants ||= people_sorted(registrants_for(unpaid_registration_ids))
  end

  # Registrants still owing who have paid some of it — listed under Paid as well so
  # the Paid names add up to the Paid amount.
  def partially_paid_registrants
    @partially_paid_registrants ||= unpaid_registrants.select { |person| registration_paid_by_registrant[person.id].positive? }
  end

  # --- Continuing-education fees ---------------------------------------------
  # CE is billed per ContinuingEducationRegistration (its own cost_cents),
  # separate from the registration fee. These mirror the registration-fee
  # methods above: paid is CE cash collected, outstanding is CE cost still owed
  # after every allocation, and the total (paid + outstanding) is the CE addend
  # in the grand total. Scoped to #money_registration_ids, so cancelled
  # registrants' CE is ignored like their fees.
  # Cash collected counts every CE; what's owed and who has CE count only
  # ContinuingEducationRegistration.counted.

  # CE cash collected across this event's active CE registrations.
  def cont_ed_paid_cents
    ce_payment_allocated_by_ce_registration.values.sum
  end

  # CE cost still owed after every allocation (payments and discounts), floored
  # per registration at zero.
  def cont_ed_outstanding_cents
    counted_ce_registrations.sum { |ce_registration| ce_due_cents(ce_registration) }
  end

  # CE fee revenue: collected plus outstanding. Mirrors registration_subtotal_cents,
  # so the CE card's Paid + Due sub-rows reconcile with this headline.
  def cont_ed_total_cents
    cont_ed_paid_cents + cont_ed_outstanding_cents
  end

  # Registrants whose CE balance is fully covered vs those still owing.
  def cont_ed_paid_count
    ce_paid_registrant_ids.size
  end

  def cont_ed_unpaid_count
    ce_unpaid_registrant_ids.size
  end

  def cont_ed_paid_registrants
    @cont_ed_paid_registrants ||= people_sorted(ce_paid_registrant_ids)
  end

  def cont_ed_unpaid_registrants
    @cont_ed_unpaid_registrants ||= people_sorted(ce_unpaid_registrant_ids)
  end

  # Everyone with CE cash on file who isn't fully paid — including CE no longer
  # counted — so the Paid names add up to the Paid amount.
  def cont_ed_partially_paid_registrants
    @cont_ed_partially_paid_registrants ||= people_sorted(cont_ed_paid_by_registrant.keys - ce_paid_registrant_ids)
  end

  # Per-registrant CE cash collected / still owed, keyed by Person id — the
  # per-person figures on the CE card's Paid / Due rows. Each sums to its total.
  def cont_ed_paid_by_registrant
    @cont_ed_paid_by_registrant ||= ce_cents_by_registrant { |ce_registration| ce_paid_cents(ce_registration) }
  end

  def cont_ed_due_by_registrant
    @cont_ed_due_by_registrant ||= ce_cents_by_registrant(counted_ce_registrations) { |ce_registration| ce_due_cents(ce_registration) }
  end

  def free?
    event.cost_cents.to_i <= 0
  end

  # Unique orgs from both the snapshot taken at registration time and the
  # registrants' affiliations that were active at the time of the event
  # (#reference_date).
  def organizations
    # Preload affiliations: the program-status breakdown classifies every org via
    # Organization#facilitator_status_on, which reads the loaded association rather
    # than re-querying per org.
    @organizations ||= Organization.where(id: organization_ids).includes(:affiliations).order(:name)
  end

  def organization_count
    organization_ids.size
  end

  # Every organization represented at this event (the same set counted by
  # organization_count) bucketed as :new, :ongoing, or :reinstated — so the three
  # buckets always total organization_count. Each org is classified as it stood on
  # the event's start date; an org with no facilitator history before then is :new.
  def program_status_counts
    @program_status_counts ||= program_status_by_organization.each_with_object({ new: 0, ongoing: 0, reinstated: 0 }) do |(_organization_id, status), counts|
      counts[status.status] += 1
    end
  end

  # The classification behind program_status_counts, carrying the anchor date and
  # reasoning each display hovers to explain.
  def program_status_by_organization
    @program_status_by_organization ||= organizations.to_h { |organization| [ organization.id, program_status_for(organization) ] }
  end

  # Registrant ids grouped by their organization's program status
  # (:new / :ongoing / :reinstated) — the people behind each program-status
  # slice, for drilling into the matching registrant list. A registrant lands in
  # a status if any of their represented orgs has it, so the buckets can overlap
  # (a registrant with a new and an ongoing org appears under both).
  def program_status_registrant_ids
    @program_status_registrant_ids ||= program_status_by_organization
      .each_with_object({ new: [], ongoing: [], reinstated: [] }) do |(organization_id, status), map|
        map[status.status].concat(organization_registrant_ids_by_org.fetch(organization_id, []).to_a)
      end
      .transform_values(&:uniq)
  end

  # Distinct program statuses for each registrant's organization(s), keyed by
  # Person id — for the registrant roster's program-status column.
  def program_statuses_by_registrant
    @program_statuses_by_registrant ||= organization_ids_by_registrant.transform_values do |organization_ids|
      organization_ids.filter_map { |organization_id| program_status_by_organization[organization_id] }.uniq(&:status)
    end
  end

  # Organization ids per registrant (Person id) — the inverse of
  # organization_registrant_ids_by_org.
  def organization_ids_by_registrant
    @organization_ids_by_registrant ||= organization_registrant_ids_by_org
      .each_with_object(Hash.new { |hash, key| hash[key] = [] }) do |(organization_id, person_ids), map|
        person_ids.each { |person_id| map[person_id] << organization_id }
      end
  end

  # Distinct registrant ids per organization, across the registration-time
  # snapshot and registrants' affiliations active at the time of the event
  # (#reference_date).
  def organization_registrant_ids_by_org
    @organization_registrant_ids_by_org ||= begin
      snapshot = EventRegistrationOrganization
        .joins(:event_registration)
        .where(event_registration_id: active_registration_ids)
        .pluck(:organization_id, "event_registrations.registrant_id")
      affiliated = Affiliation.active_by_date_on(reference_date)
        .where(person_id: registrant_ids)
        .pluck(:organization_id, :person_id)
      (snapshot + affiliated).each_with_object(Hash.new { |hash, key| hash[key] = Set.new }) do |(organization_id, person_id), map|
        map[organization_id] << person_id if organization_id
      end
    end
  end

  # Distinct registrant count per organization.
  def organization_counts
    @organization_counts ||= organization_registrant_ids_by_org.transform_values(&:size)
  end

  # Scholarship-recipient count per organization (registrants awarded a
  # scholarship this event), keyed by organization id — flags which orgs are
  # "scholarship organizations" on the background Organizations breakdown. Only
  # orgs with at least one recipient appear.
  def scholarship_recipient_count_by_org
    @scholarship_recipient_count_by_org ||= begin
      recipient_ids = scholarship_recipient_ids.to_set
      organization_registrant_ids_by_org.each_with_object({}) do |(organization_id, person_ids), map|
        count = person_ids.count { |person_id| recipient_ids.include?(person_id) }
        map[organization_id] = count if count.positive?
      end
    end
  end

  # Registrant ids tied to at least one organization — the people behind the
  # organizations count.
  def organization_registrant_ids
    @organization_registrant_ids ||= organization_registrant_ids_by_org.values.flat_map(&:to_a).uniq
  end

  # Organization names per registrant id (Person id), for registrant tooltips.
  # Built from the same snapshot + active-affiliation data as the organizations
  # breakdown, so the names match the Organizations count.
  def organization_names_by_registrant
    @organization_names_by_registrant ||= begin
      names_by_id = organizations.index_by(&:id)
      organization_registrant_ids_by_org.each_with_object(Hash.new { |hash, key| hash[key] = [] }) do |(organization_id, person_ids), map|
        organization = names_by_id[organization_id]
        next unless organization
        person_ids.each { |person_id| map[person_id] << organization.name }
      end
    end
  end

  # A short location label per registrant id: the US state abbreviation for
  # domestic addresses, or the country's ISO 3-letter code for international ones
  # (e.g. "CA", "CAN"). Built from each registrant's active address, preferring
  # the primary one. Registrants without an address on file are omitted.
  def location_label_by_registrant
    @location_label_by_registrant ||= Address
      .active
      .where(addressable_type: "Person", addressable_id: registrant_ids)
      .order(primary: :desc, updated_at: :desc)
      .pluck(:addressable_id, :state, :country)
      .each_with_object({}) do |(person_id, state, country), map|
        next if map.key?(person_id)
        label = location_label(state, country)
        map[person_id] = label if label.present?
      end
  end

  # Primary sector name(s) per registrant (Person id) — the inverse of
  # primary_sector_registrant_ids_by_sector, for the roster's Primary sector
  # column. Reuses the already-computed primary-sector data (no extra queries).
  def primary_sector_names_by_registrant
    @primary_sector_names_by_registrant ||= names_by_registrant(primary_sectors, primary_sector_registrant_ids_by_sector)
  end

  # Primary age group name(s) per registrant (Person id) — the inverse of
  # age_group_registrant_ids_by_category, for the roster's Primary age group column.
  def primary_age_group_names_by_registrant
    @primary_age_group_names_by_registrant ||= names_by_registrant(age_groups, age_group_registrant_ids_by_category)
  end

  # Registrant (Person) ids with counted continuing education this event.
  def ce_registrant_ids
    @ce_registrant_ids ||= ce_registrant_ids_for(counted_ce_registrations)
  end

  # Distinct registrants with continuing education — the CE subtotal + pie share.
  def ce_registrant_count
    ce_registrant_ids.size
  end

  # Distinct registrants an admin has denied CE — the CE card's denial badge. Read
  # from the already-loaded CE records, so it costs no extra query.
  def ce_denied_count
    @ce_denied_count ||= ce_registrant_ids_for(ce_registrations.reject(&:approved?)).size
  end

  # Distinct registrants whose approved CE went unpaid past the payment deadline —
  # the CE card's lapsed badge.
  def ce_lapsed_count
    @ce_lapsed_count ||= ce_registrant_ids_for(ce_registrations.select(&:approved?) - counted_ce_registrations).size
  end

  # First continuing-education registration per registrant (Person id), for the
  # roster's CE column: its icon links to editing this record when present.
  def ce_registration_by_registrant
    @ce_registration_by_registrant ||= ce_registrations.each_with_object({}) do |ce_registration, map|
      registrant_id = registrant_id_by_registration[ce_registration.event_registration_id]
      map[registrant_id] ||= ce_registration if registrant_id
    end
  end

  # Every sector tagged on registrants (primary + additional), backing the
  # "All sectors" chart. The "Primary sector" chart instead uses
  # #primary_sectors / #primary_sector_counts, which read only the dropdown.
  def sectors
    @sectors ||= Sector.where(id: registrant_sector_ids).order(:name)
  end

  # Sectors registrants named as their single primary sector (the
  # registration dropdown), ordered for the "Primary sector" chart.
  def primary_sectors
    @primary_sectors ||= Sector.where(id: primary_sector_counts.keys).order(:name)
  end

  # Distinct-registrant count per sector named as the primary sector.
  def primary_sector_counts
    @primary_sector_counts ||= primary_sector_registrant_ids_by_sector.transform_values(&:size)
  end

  # Registrant ids per primary sector, for the chart's per-row drill-in links.
  def primary_sector_registrant_ids_by_sector
    @primary_sector_registrant_ids_by_sector ||= primary_sector_rows
      .group_by(&:last)
      .transform_values { |rows| rows.map(&:first).uniq }
  end

  # Distinct registrant count per sector.
  def sector_counts
    @sector_counts ||= SectorableItem
      .where(sectorable_type: "Person", sectorable_id: registrant_ids)
      .distinct
      .group(:sector_id)
      .count(:sectorable_id)
  end

  # Registrant ids that belong to at least one sector — the people behind the
  # sectors count.
  def sector_registrant_ids
    @sector_registrant_ids ||= SectorableItem
      .where(sectorable_type: "Person", sectorable_id: registrant_ids)
      .distinct
      .pluck(:sectorable_id)
  end

  # Distinct sectors registrants named as their primary sector, and distinct
  # sectors that appear as an additional (non-primary) tag. These OVERLAP — a
  # sector can be primary for one registrant and additional for another, so the
  # two counts can each be up to the sectors total and may sum to more than it.
  def primary_sector_count
    primary_sector_ids.size
  end

  def additional_sectors_count
    additional_sectors_ids.size
  end

  # Registrant (Person) ids who named a primary sector, and those who tagged a
  # sector without naming it primary — drill targets for the sectors subtitle.
  # A registrant can appear in both when their additional sectors differ from
  # their primary one.
  def primary_sector_registrant_ids
    primary_sector_rows.map(&:first).uniq
  end

  def additional_sectors_registrant_ids
    primary_pairs = primary_sector_rows.to_set
    registrant_sector_pairs.reject { |pair| primary_pairs.include?(pair) }.map(&:first).uniq
  end

  # Free-text "Other" sectors registrants typed, kept as OtherResponse records
  # (never real sector tags). These back two things on the background report: a
  # single aggregate "Other" bucket in the "All sectors" chart (#..._count /
  # #..._registrant_ids), and a separate "Other responses" detail list of the
  # actual typed values (#..._rows). Only visible (pending/kept) responses count
  # — dismissed/promoted ones drop off. "Other" is an additional-sector answer
  # only (the primary dropdown omits it), so it never touches the primary chart.
  def other_sector_response_count
    other_sector_response_registrant_ids.size
  end

  # Distinct registrant ids with at least one visible other-sector response.
  def other_sector_response_registrant_ids
    @other_sector_response_registrant_ids ||= visible_other_sector_responses
      .map(&:owner_id).uniq
  end

  # The distinct typed values, each as [ text, registrant_count, registrant_ids ],
  # for the "Other responses" detail card. Grouped by normalized text so the same
  # answer typed with different casing/whitespace collapses into one row (the
  # display text is the first spelling on file). Ordered by count desc, then text.
  def other_sector_response_rows
    @other_sector_response_rows ||= visible_other_sector_responses
      .group_by(&:normalized_text)
      .map do |_normalized, responses|
        ids = responses.map(&:owner_id).uniq
        [ responses.first.text, ids.size, ids ]
      end
      .sort_by { |text, count, _ids| [ -count, text.downcase ] }
  end

  # Primary age group(s) served, read from registrants' answers to the
  # registration form's "primary_age_group" question (each answer stores the
  # chosen AgeRange category ids, ", "-joined). Resolved to AgeRange categories,
  # ordered by position then name.
  def age_groups
    @age_groups ||= Category.age_ranges
      .where(id: age_group_counts.keys)
      .ordered_by_position_and_name
  end

  # Distinct registrant count per age-group category, from registration responses.
  # Keyed by Category id, so it pairs with age_groups for the view.
  def age_group_counts
    @age_group_counts ||= age_group_answer_rows
      .group_by(&:last)
      .transform_values { |rows| rows.map(&:first).uniq.size }
  end

  # Registrant ids who answered the primary age group question.
  def age_group_registrant_ids
    @age_group_registrant_ids ||= age_group_answer_rows.map(&:first).uniq
  end

  # Registrant ids per age-group category, keyed by Category id — the people
  # behind each age-group row, for drilling into the matching registrant list.
  def age_group_registrant_ids_by_category
    @age_group_registrant_ids_by_category ||= age_group_answer_rows
      .group_by(&:last)
      .transform_values { |rows| rows.map(&:first).uniq }
  end

  # Every age group (primary + additional) served, read from registrants'
  # answers to BOTH the primary and additional age group registration
  # questions, backing the "All age groups" chart. The
  # "Primary age group" chart instead uses #age_groups / #age_group_counts,
  # which read only the primary question.
  def all_age_groups
    @all_age_groups ||= Category.age_ranges
      .where(id: all_age_group_counts.keys)
      .ordered_by_position_and_name
  end

  # Distinct registrant count per age-group category across both age group
  # questions, deduped per [ registrant, category ]. Keyed by Category id, so it
  # pairs with all_age_groups for the view.
  def all_age_group_counts
    @all_age_group_counts ||= all_age_group_answer_rows
      .group_by(&:last)
      .transform_values { |rows| rows.map(&:first).uniq.size }
  end

  # Registrant ids per age-group category across both questions, keyed by
  # Category id — the people behind each "All age groups" row, for drilling into
  # the matching registrant list.
  def all_age_group_registrant_ids_by_category
    @all_age_group_registrant_ids_by_category ||= all_age_group_answer_rows
      .group_by(&:last)
      .transform_values { |rows| rows.map(&:first).uniq }
  end

  def referral_source_field
    registration_form_field(FormField::REFERRAL_SOURCE_FIELD_IDENTIFIER)
  end

  # Distinct registrant count per referral-source answer, as [ label, count ] rows
  # scoped to submissions made for THIS event (a registration form can be shared
  # across events). A "specify" answer ("Other: Facebook") collapses to its option
  # label, matching how the form results page (FormResponseAggregator) charts the
  # same question.
  def referral_source_counts
    @referral_source_counts ||= referral_source_rows
      .group_by(&:last)
      .map { |label, rows| [ label, rows.map(&:first).uniq.size ] }
      .sort_by { |label, count| [ -count, label ] }
  end

  # The US states registrants are in on the event date — work, else home (PersonLocations).
  def states
    @states ||= state_registrant_ids_by_state.keys.sort
  end

  def state_counts
    @state_counts ||= state_registrant_ids_by_state.transform_values(&:size)
  end

  def state_registrant_ids
    @state_registrant_ids ||= state_registrant_ids_by_state.values.flatten.uniq
  end

  def state_registrant_ids_by_state
    locations.registrant_ids_by_state
  end

  # The countries registrants are in (PersonLocations).
  def countries
    @countries ||= country_registrant_ids_by_country.keys.sort
  end

  def country_counts
    @country_counts ||= country_registrant_ids_by_country.transform_values(&:size)
  end

  def country_registrant_ids
    @country_registrant_ids ||= country_registrant_ids_by_country.values.flatten.uniq
  end

  # School districts across active registrants' affiliation organization addresses
  # (Affiliation#organization_address → Address#district), sorted by name.
  def school_districts
    @school_districts ||= school_district_registrant_ids_by_district.keys.sort
  end

  # Distinct registrant count per school district.
  def school_district_counts
    @school_district_counts ||= school_district_registrant_ids_by_district.transform_values(&:size)
  end

  # Registrant ids affiliated with at least one school district.
  def school_district_registrant_ids
    @school_district_registrant_ids ||= affiliation_district_pairs.map(&:last).uniq
  end

  def country_registrant_ids_by_country
    locations.registrant_ids_by(:country)
  end

  # Registrant ids per school district, for the breakdown's per-row drill-in. A
  # registrant affiliated in more than one district appears under each.
  def school_district_registrant_ids_by_district
    @school_district_registrant_ids_by_district ||= affiliation_district_pairs
      .each_with_object(Hash.new { |hash, key| hash[key] = Set.new }) do |(district, person_id), map|
        map[district] << person_id
      end
      .transform_values(&:to_a)
  end

  # [ state, county ] pairs registrants are in. Pairing in the state lets the
  # manage filter disambiguate same-named counties ("CA - Warren" vs "NY - Warren").
  def counties
    locations.counties
  end

  # Life experiences captured at registration: StoryPopulation categories tagged
  # onto registrants. Ordered by name.
  def life_experiences
    @life_experiences ||= Category.where(id: registrant_life_experience_ids).order(:name)
  end

  # Distinct registrant count per life-experience category, keyed by Category id.
  def life_experience_counts
    @life_experience_counts ||= life_experience_items
      .distinct
      .group(:category_id)
      .count(:categorizable_id)
  end

  # Registrant ids tagged with at least one life experience.
  def life_experience_registrant_ids
    @life_experience_registrant_ids ||= life_experience_items.distinct.pluck(:categorizable_id)
  end

  # Registrant ids per life-experience category, keyed by Category id — the
  # people behind each row, for drilling into the matching registrant list.
  def life_experience_registrant_ids_by_category
    @life_experience_registrant_ids_by_category ||= life_experience_items
      .distinct
      .pluck(:category_id, :categorizable_id)
      .group_by(&:first)
      .transform_values { |rows| rows.map(&:last).uniq }
  end

  private

  def locations
    @locations ||= PersonLocations.new(active_registrations.select(:registrant_id), on: reference_date)
  end

  # [ [ district, registrant_id ], ... ] from the affiliations linked to this event's
  # active registrations (the org each registrant registered under), via the
  # affiliation's chosen organization address (Affiliation#organization_address →
  # Address#district). Registrations whose affiliation has no organization address, or
  # whose org address has a blank district, are absent. A registrant who registered
  # under more than one district appears once per district.
  def affiliation_district_pairs
    @affiliation_district_pairs ||= begin
      pairs = Affiliation
        .where(event_registration_id: active_registration_ids)
        .where.not(organization_address_id: nil)
        .pluck(:organization_address_id, :person_id)
      district_by_address_id = Address
        .active
        .where(id: pairs.map(&:first).uniq)
        .where.not(district: [ nil, "" ])
        .pluck(:id, :district)
        .to_h
      pairs.filter_map do |address_id, person_id|
        district = district_by_address_id[address_id]
        [ district, person_id ] if district
      end
    end
  end

  def active_registrations
    @active_registrations ||= event.event_registrations.active
  end

  def active_registration_ids
    @active_registration_ids ||= active_registration_sign_ups.map(&:first)
  end

  def active_registration_sign_ups
    @active_registration_sign_ups ||= active_registrations.pluck(:id, :created_at)
  end

  def program_day(time)
    time.in_time_zone(Event::PROGRAM_ZONE).to_date
  end

  # Every month from the first to the last with a count, zeros filled in, latest 12.
  def counts_by_month(dates)
    return {} if dates.empty?

    counts = dates.map(&:beginning_of_month).tally
    first, last = counts.keys.minmax
    months = [ first ]
    months << months.last.next_month while months.last < last
    months.last(12).index_with { |month| counts.fetch(month, 0) }
  end

  # Ids of active registrations that have at least one organization linked.
  def linked_registration_ids
    @linked_registration_ids ||= EventRegistrationOrganization
      .where(event_registration_id: active_registration_ids)
      .distinct
      .pluck(:event_registration_id)
  end

  # The money basis, kept apart from the people figures: every registration of this
  # event holding money, including a transferred-out reg no longer in the headcount.
  # Each allocation counts at the event of the reg it sits on, so a transfer's money
  # is counted once, split across its two events. (#2947)
  def money_registrations
    @money_registrations ||= event.event_registrations.holding_money
  end

  def money_registration_ids
    @money_registration_ids ||= money_registrations.pluck(:id)
  end

  # The two halves of any transfer touching this event.
  def transfer_registration_ids
    @transfer_registration_ids ||= money_registrations.where(status: "transferred_out")
      .or(money_registrations.transferred_in).pluck(:id)
  end

  def registrant_ids
    @registrant_ids ||= active_registrations.pluck(:registrant_id)
  end

  # Registrant (Person) ids grouped by outcome, for the attendance breakdown's
  # counts and drill-downs.
  def registrant_ids_by_outcome
    @registrant_ids_by_outcome ||= event.event_registrations
      .pluck(:status, :status_before_transfer, :registrant_id)
      .group_by { |status, status_before_transfer, _id| EventRegistration.outcome_for(status, status_before_transfer) }
      .transform_values { |rows| rows.map(&:last) }
  end

  # Registrant (Person) ids for registrations transferred in from another event.
  def transferred_in_registrant_ids
    @transferred_in_registrant_ids ||= event.event_registrations.transferred_in.pluck(:registrant_id)
  end

  # The event's own start date, not #reference_date's today-fallback: an undated
  # event has no anchor, and the annual report reads it year-anchored too — the
  # two must not diverge.
  def program_status_for(organization)
    organization.facilitator_program_status(as_of: event.starts_on)
  end

  # The fixed point in time the organization breakdown is reported as of: the
  # event's start. Everything keyed off affiliations being "active" uses this
  # instead of the current date, so revisiting a past event always shows the same
  # numbers regardless of affiliations that have started or ended since.
  def reference_date
    @reference_date ||= event.starts_on || Date.current
  end

  # Scholarships to RECOGNIZE recipients at this event: awards on this event's own
  # registrations, plus awards on the SOURCE registrations of anyone transferred
  # in. Drives every recipient figure (the "hat", count, pie, org and city
  # breakdowns, recipients page); dollar totals read #money_scholarships. (#1944)
  def recognized_scholarships
    @recognized_scholarships ||= scholarships.includes(grant: :funder).to_a +
      transferred_in_source_scholarships.reject(&:agreement_declined?)
  end

  def scholarship_recipient_ids
    @scholarship_recipient_ids ||= recognized_scholarships.map(&:recipient_id).uniq
  end

  # The earlier stops' scholarships for everyone transferred into this event.
  def transferred_in_source_scholarships
    transferred_in_ids = active_registrations.transferred_in.ids
    chains = TransferChains.new(transferred_in_ids)
    source_ids = transferred_in_ids.flat_map { |id| chains.earlier_stop_ids(id) }.uniq
    return [] if source_ids.empty?

    scholarships_on(source_ids).includes(grant: :funder).to_a
  end

  # Grouping key for an applicant's funder: the funder identity when the
  # scholarship is drawn from a grant (so a funder's grants share a bucket), else
  # the unfunded / no-scholarship bucket.
  def funder_key_for(person)
    scholarship = scholarship_by_recipient[person.id]
    return :none unless scholarship
    funder = scholarship.grant&.funder
    return :unfunded unless funder
    [ funder.class.name, funder.id ]
  end

  # Builds a FunderGroup from a bucket of applicants that share a funder, reading
  # the funder name, funder record, and location from any member's scholarship (they're
  # identical across the bucket).
  def build_applicant_funder_group(people)
    scholarship = scholarship_by_recipient[people.first.id]
    grant = scholarship&.grant
    funder = grant&.funder
    name = if scholarship.nil?
      FUNDER_NONE_LABEL
    else
      grant&.funder_name.presence || FUNDER_UNFUNDED_LABEL
    end
    FunderGroup.new(name: name, funder: funder, location: funder_location(funder), people: people)
  end

  # "City, State" from the funder's first active address — works for either an
  # Organization or a Person funder (both are addressable). Nil when the funder
  # has no address or isn't addressable.
  def funder_location(funder)
    return unless funder.respond_to?(:addresses)
    address = funder.addresses.active.first
    return unless address
    [ address.city, address.state ].compact_blank.join(", ").presence
  end

  # Alphabetical by funder, with the unfunded and no-scholarship buckets last.
  def funder_group_sort_key(label)
    pinned = case label
    when FUNDER_UNFUNDED_LABEL then 1
    when FUNDER_NONE_LABEL then 2
    else 0
    end
    [ pinned, label.to_s.downcase ]
  end

  # Registrant (Person) ids behind active registrations that opted into a
  # shout-out — the candidates for the recipients page shout-out block.
  def shoutout_registrant_ids
    @shoutout_registrant_ids ||= active_registrations.where(shoutout: true).pluck(:registrant_id)
  end

  # People who opted into a shout-out, sorted by display name, with affiliations,
  # organizations, sectors, and age-range categories preloaded for the shout-out
  # block (org link + the primary sector / age-group parenthetical).
  def shoutout_registrants
    @shoutout_registrants ||= Person
      .where(id: shoutout_registrant_ids)
      .includes({ affiliations: :organization }, { sectorable_items: :sector }, { categories: :category_type })
      .sort_by(&:name)
  end

  # The person's primary sector: the sector they marked primary, falling
  # back to their first sector alphabetically. Nil when they have none.
  def primary_sector_name_for(person)
    person.sectorable_items_primary_first.first&.sector&.name
  end

  # The person's age group(s) served, from their AgeRange profile tags, ", "-joined.
  # Nil when they have none.
  def age_group_text_for(person)
    person.categories.select { |category| category.category_type&.name == "AgeRange" }.map(&:name).join(", ").presence
  end

  # Ids of every form submission the applicants made for this event's forms —
  # the registration form and/or the scholarship form.
  def applicant_submission_ids
    @applicant_submission_ids ||= FormSubmission
      .where(person_id: scholarship_applicant_ids, form_id: event.forms.ids)
      .pluck(:id)
  end

  # Non-blank answers for the given field identifiers across the applicants'
  # event submissions, grouped by Person id, with fields and submissions
  # preloaded.
  def applicant_answers_for(identifiers)
    FormAnswer
      .joins(:form_field)
      .where(form_submission_id: applicant_submission_ids)
      .where(form_fields: { field_identifier: identifiers })
      .where.not(submitted_answer: [ nil, "" ])
      .includes(:form_field, :form_submission)
      .group_by { |answer| answer.form_submission.person_id }
  end

  # Keep one answer per question, ordered to match the scholarship section, so a
  # recipient who answered the same question on two submissions shows it once.
  def dedupe_answers(answers)
    answers
      .group_by { |answer| answer.form_field&.field_identifier }
      .values
      .map(&:first)
      .sort_by { |answer| SCHOLARSHIP_ANSWER_IDENTIFIERS.index(answer.form_field&.field_identifier) || SCHOLARSHIP_ANSWER_IDENTIFIERS.length }
  end

  def registration_allocations
    Allocation.where(allocatable_type: "EventRegistration", allocatable_id: money_registration_ids)
  end

  def allocated_by_registration
    @allocated_by_registration ||= registration_allocations.group(:allocatable_id).sum(:amount)
  end

  # What each active registration still owes.
  def due_cents_by_registration
    @due_cents_by_registration ||= RegistrationBalances.new(active_registration_ids).due_cents_by_id
  end

  # Continuing-education registrations counted for this event — the basis for every
  # CE money figure and for the CE registrant counts / pie. Includes a
  # transferred-out reg's paid stub (counted here, where it was paid) and a
  # transferred-in reg's own carried record (counted at the event it now credits). (#1944)
  def ce_registrations
    @ce_registrations ||= ContinuingEducationRegistration
      .where(event_registration_id: money_registration_ids)
      .to_a
  end

  def counted_ce_registrations
    @counted_ce_registrations ||= begin
      counted_ids = ContinuingEducationRegistration.counted.where(id: ce_registrations.map(&:id)).pluck(:id).to_set
      ce_registrations.select { |ce_registration| counted_ids.include?(ce_registration.id) }
    end
  end

  def ce_allocations
    Allocation.where(allocatable_type: "ContinuingEducationRegistration", allocatable_id: ce_registrations.map(&:id))
  end

  # Allocations against this event's CE registrations, grouped by CE registration
  # id: all sources (for outstanding) and payments only (for collected).
  def ce_allocated_by_ce_registration
    @ce_allocated_by_ce_registration ||= ce_allocations.group(:allocatable_id).sum(:amount)
  end

  def ce_payment_allocated_by_ce_registration
    @ce_payment_allocated_by_ce_registration ||= ce_allocations
      .where(source_type: "Payment")
      .group(:allocatable_id)
      .sum(:amount)
  end

  # CE cash collected on one CE registration (payment allocations only).
  def ce_paid_cents(ce_registration)
    ce_payment_allocated_by_ce_registration.fetch(ce_registration.id, 0)
  end

  # CE cost still owed on one CE registration after every allocation, floored at zero.
  def ce_due_cents(ce_registration)
    [ ce_registration.cost_cents.to_i - ce_allocated_by_ce_registration.fetch(ce_registration.id, 0), 0 ].max
  end

  # Registrant (Person) ids with counted CE still owing.
  def ce_unpaid_registrant_ids
    @ce_unpaid_registrant_ids ||= ce_registrant_ids_for(counted_ce_registrations.select { |ce_registration| ce_due_cents(ce_registration).positive? })
  end

  # Registrants whose whole CE balance is covered, counted or not — so a paid CE an
  # admin later denied still lists beside the cash it brought in.
  def ce_paid_registrant_ids
    @ce_paid_registrant_ids ||= ce_registrant_ids_for(ce_registrations) -
      ce_registrant_ids_for(ce_registrations.select { |ce_registration| ce_due_cents(ce_registration).positive? })
  end

  def ce_registrant_ids_for(records)
    records.filter_map { |ce_registration| registrant_id_by_registration[ce_registration.event_registration_id] }.uniq
  end

  # Roll a per-CE-registration cents figure (from the block) up to a
  # { Person id => cents } hash, dropping zeros.
  def ce_cents_by_registrant(records = ce_registrations)
    records.each_with_object(Hash.new(0)) do |ce_registration, map|
      registrant_id = registrant_id_by_registration[ce_registration.event_registration_id]
      next unless registrant_id
      cents = yield(ce_registration)
      map[registrant_id] += cents if cents.positive?
    end
  end

  # Payments tied to this event's bulk payment form submissions. Scoped by the
  # submission's own event_id (matching the bulk payments page) rather than the
  # shared form's event_forms, so a form reused across events doesn't pull in
  # other events' submissions.
  def bulk_payments
    @bulk_payments ||= Payment.where(
      form_submission_id: event.form_submissions.where(role: "bulk_payment").select(:id)
    )
  end

  # Every award on this event's active registrations, declined included — the
  # display lookups still surface a declined award (badged). Money and counts run
  # off #scholarships, which drops them.
  def all_scholarships
    @all_scholarships ||= scholarships_on(active_registration_ids)
  end

  def scholarships
    @scholarships ||= all_scholarships.not_declined
  end

  # The awards behind the dollar figures. Wider than #scholarships, which answers
  # who's a recipient at this event: a transfer's award counts its dollars at the
  # event transferred into, per ScholarshipDollarRegistrations.
  def money_scholarships
    @money_scholarships ||= scholarships_on(ScholarshipDollarRegistrations.new(money_registration_ids).award_registration_ids).not_declined
  end

  def scholarships_on(registration_ids)
    scope = Scholarship
      .joins(:allocation)
      .where(allocations: { allocatable_type: "EventRegistration", allocatable_id: registration_ids })
    scope = scope.from_funder(@scholarship_funder) if @scholarship_funder
    scope
  end

  # Externally funded = backed by a grant whose funder isn't the org itself.
  def funded_scholarships
    money_scholarships.externally_funded(self_funded_grant_ids)
  end

  # Org-subsidized = no grant, or a grant the org (AWBW) self-funded.
  def unfunded_scholarships
    money_scholarships.org_subsidized(self_funded_grant_ids)
  end

  # Ids of grants the org self-funded; memoized so the funded/unfunded split
  # doesn't re-run Grant.self_funded_ids (a Setting.app_organization + pluck) per call.
  def self_funded_grant_ids
    @self_funded_grant_ids ||= Grant.self_funded_ids
  end

  # Nothing owed here. A transfer only lists at an event holding some of its money,
  # so a reg paid in full at the old event doesn't read as paid at the new one too.
  def paid_registration_ids
    @paid_registration_ids ||= money_registration_ids.select do |id|
      next false if due_cents_by_registration[id].positive?

      transfer_registration_ids.exclude?(id) || allocated_by_registration.fetch(id, 0).positive?
    end
  end

  def unpaid_registration_ids
    @unpaid_registration_ids ||= due_cents_by_registration.select { |_id, due| due.positive? }.keys
  end

  def registrant_id_by_registration
    @registrant_id_by_registration ||= money_registrations.pluck(:id, :registrant_id).to_h
  end

  def registrants_for(registration_ids)
    registration_ids.filter_map { |id| registrant_id_by_registration[id] }
  end

  def people_sorted(person_ids)
    Person.where(id: person_ids).sort_by(&:name)
  end

  # Recipient Person records for the given ids, name-sorted, drawn from the
  # already-loaded money_scholarship_registrants so a funded/unfunded split reuses one query.
  def recipients_for(recipient_ids)
    recipient_ids.filter_map { |id| scholarship_recipients_by_id[id] }.sort_by(&:name)
  end

  def scholarship_recipients_by_id
    @scholarship_recipients_by_id ||= money_scholarship_registrants.index_by(&:id)
  end

  def organization_ids
    @organization_ids ||= begin
      snapshot_ids = EventRegistrationOrganization
        .where(event_registration_id: active_registration_ids)
        .pluck(:organization_id)
      affiliated_ids = Affiliation.active_by_date_on(reference_date)
        .where(person_id: registrant_ids)
        .pluck(:organization_id)
      (snapshot_ids + affiliated_ids).compact.uniq
    end
  end

  def registrant_sector_ids
    @registrant_sector_ids ||= SectorableItem
      .where(sectorable_type: "Person", sectorable_id: registrant_ids)
      .distinct
      .pluck(:sector_id)
  end

  # CategorizableItem rows tying registrants to StoryPopulation (life-experience)
  # categories — the source for the life-experience breakdown.
  def life_experience_items
    CategorizableItem
      .joins(category: :category_type)
      .where(categorizable_type: "Person", categorizable_id: registrant_ids)
      .where(category_types: { name: "StoryPopulation" })
  end

  def registrant_life_experience_ids
    @registrant_life_experience_ids ||= life_experience_items.distinct.pluck(:category_id)
  end

  # [ person_id, age_group_category_id ] for every AgeRange selection in active
  # registrants' "primary_age_group" registration answers. Deduped per
  # [ person, category ].
  def age_group_answer_rows
    @age_group_answer_rows ||= age_group_rows_for(FormField::PRIMARY_AGE_GROUP_FIELD_IDENTIFIERS)
  end

  # Same, but across BOTH the primary and additional age group questions —
  # the union backing the "All age groups" breakdown.
  def all_age_group_answer_rows
    @all_age_group_answer_rows ||= age_group_rows_for(FormField::AGE_GROUP_FIELD_IDENTIFIERS)
  end

  # [ person_id, age_group_category_id ] rows for the registration fields with
  # the given identifier(s). Each answer text is a ", "-joined list of category
  # ids (the checkbox values); non-numeric tokens (legacy free text) are ignored.
  # Deduped per [ person, category ], so a category chosen in more than one field
  # counts once.
  def age_group_rows_for(identifiers)
    field_ids = registration_form_field_ids(identifiers)
    return [] if field_ids.empty?

    FormAnswer
      .where(form_field_id: field_ids)
      .joins(:form_submission)
      .where(form_submissions: { event_id: event.id, person_id: registrant_ids })
      .pluck(Arel.sql("form_submissions.person_id"), :submitted_answer)
      .flat_map do |person_id, submitted_answer|
        submitted_answer.to_s.split(",").map(&:strip)
          .select { |token| token.match?(/\A\d+\z/) }
          .map { |token| [ person_id, token.to_i ] }
      end
      .uniq
  end

  # Distinct sector ids registrants named as their primary sector, limited
  # to sectors actually represented among registrants.
  def primary_sector_ids
    @primary_sector_ids ||= primary_sector_rows.map(&:last).uniq & registrant_sector_ids
  end

  # Distinct sectors a registrant has as a tag without having named that sector as
  # their own primary sector. Overlaps primary_sector_ids when a sector is
  # primary for one registrant and additional for another.
  def additional_sectors_ids
    @additional_sectors_ids ||= begin
      primary_pairs = primary_sector_rows.to_set
      registrant_sector_pairs.reject { |pair| primary_pairs.include?(pair) }.map(&:last).uniq
    end
  end

  # Visible (pending/kept) sector "Other" responses owned by the registrants,
  # loaded once and reused by the aggregate + detail methods above. Ordered by id
  # so the display spelling picked per group is stable (first one on file).
  def visible_other_sector_responses
    @visible_other_sector_responses ||= OtherResponse
      .sectors
      .visible
      .where(owner_type: "Person", owner_id: registrant_ids)
      .order(:id)
      .to_a
  end

  # [ person_id, sector_id ] pairs for every sector tag on the registrants.
  def registrant_sector_pairs
    @registrant_sector_pairs ||= SectorableItem
      .where(sectorable_type: "Person", sectorable_id: registrant_ids)
      .distinct
      .pluck(:sectorable_id, :sector_id)
  end

  # [ person_id, sector_id ] pairs from registrants' primary sector answers.
  # Read from the single-select dropdown (PRIMARY_SECTOR_FIELD_IDENTIFIERS); the
  # multi-select checkbox field collects the Additional sectors.
  def primary_sector_rows
    field = registration_form_field(FormField::PRIMARY_SECTOR_FIELD_IDENTIFIERS)
    return [] unless field

    FormAnswer
      .where(form_field_id: field.id)
      .joins(:form_submission)
      .where(form_submissions: { event_id: event.id, person_id: registrant_ids })
      .pluck(Arel.sql("form_submissions.person_id"), :submitted_answer)
      .flat_map do |person_id, submitted_answer|
        submitted_answer.to_s.split(",").map(&:strip)
          .select { |token| token.match?(/\A\d+\z/) }
          .map { |token| [ person_id, token.to_i ] }
      end
      .uniq
  end

  # [ person_id, label ] pairs from registrants' referral-source answers on this
  # event's submissions, with a "specify" answer folded to its option label.
  # Deduped per [ registrant, label ], so a registrant who submitted the form
  # twice counts once.
  def referral_source_rows
    field = referral_source_field
    return [] unless field

    specify_labels = field.specify_option_labels.to_set
    FormAnswer
      .where(form_field_id: field.id)
      .joins(:form_submission)
      .where(form_submissions: { event_id: event.id, person_id: registrant_ids })
      .pluck(Arel.sql("form_submissions.person_id"), :submitted_answer)
      .flat_map do |person_id, submitted_answer|
        submitted_answer.to_s.split(", ").map(&:strip).reject(&:blank?).map do |raw|
          base = raw.split(": ", 2).first
          [ person_id, specify_labels.include?(base) ? base : raw ]
        end
      end
      .uniq
  end

  # The registration form field with the given identifier, if the event's
  # registration form asks it. Memoized per identifier.
  def registration_form_field(identifier)
    @registration_form_fields ||= {}
    return @registration_form_fields[identifier] if @registration_form_fields.key?(identifier)
    @registration_form_fields[identifier] = event.registration_form&.form_fields&.find_by(field_identifier: identifier)
  end

  # Ids of the registration form fields matching any of the given identifier(s) —
  # for questions that can span more than one field (e.g. the primary + additional
  # age group fields). Returns [] when the event has no registration form.
  def registration_form_field_ids(identifiers)
    event.registration_form&.form_fields&.where(field_identifier: identifiers)&.ids || []
  end

  # State abbreviation for a US address, otherwise the country's ISO 3-letter
  # code; falls back to the (uppercased) state when the country can't be resolved.
  def location_label(state, country)
    return state.to_s.strip.upcase.presence if domestic_country?(country)
    country_alpha3(country) || state.to_s.strip.upcase.presence
  end

  # Invert a { record_id => [ person_id ] } map into { person_id => [ record.name ] },
  # iterating the ordered records so each registrant's names keep that order.
  def names_by_registrant(records, registrant_ids_by_id)
    records.each_with_object(Hash.new { |hash, key| hash[key] = [] }) do |record, map|
      registrant_ids_by_id.fetch(record.id, []).each { |person_id| map[person_id] << record.name }
    end
  end

  # Treat a blank country as domestic (US addresses often omit it).
  def domestic_country?(country)
    return true if country.blank?
    resolved_country(country)&.alpha3 == "USA"
  end

  def country_alpha3(country)
    return if country.blank?
    resolved_country(country)&.alpha3 || country.gsub(/[^A-Za-z]/, "").first(3).upcase.presence
  end

  def resolved_country(country)
    @resolved_countries ||= {}
    return @resolved_countries[country] if @resolved_countries.key?(country)
    @resolved_countries[country] = ISO3166::Country.find_country_by_any_name(country)
  end
end
