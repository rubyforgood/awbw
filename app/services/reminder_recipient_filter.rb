# Decides which event registrations on the bulk reminder page still match the
# admin's filters. The page keeps every registrant visible and only unchecks the
# ones that don't match, so this returns the set of matching ids rather than a
# narrowed list. Matching runs in memory against the already-loaded registrations
# (the action loads them all up front) so the predicates can lean on associations
# like scholarships, grants, organizations, comments and the registrant's user
# account without extra per-filter SQL.
class ReminderRecipientFilter
  # Free-text inputs matched in memory against the loaded registrations.
  # `funder_name` is a free-text search on the scholarship funder's name — kept
  # distinct from the awbw/external funding-source `funder` scope so the shared
  # roster/picker filter bar can't collide the two on the roster.
  TEXT_KEYS = %i[ name reg_org funder_name comment email ].freeze
  # Dropdown filters shared with the registrants roster. They reuse the
  # EventRegistration scopes (run once as a query) so both pages stay in sync —
  # same param names, options, and semantics.
  DROPDOWN_KEYS = %i[
    attendance_status payment_status payment_method ce_status scholarship
    submission_status comment_status org_status account_status state county
  ].freeze
  # Picker-only dropdowns that don't map to a shared roster scope. `topic_subscription`
  # keeps registrants whose person holds an active subscription to any of the chosen
  # topic subscription lists; matched in memory against the registrant's topic_subscriptions.
  PICKER_KEYS = %i[ topic_subscription ].freeze
  # The City search plus the State and County dropdowns. Resolved as one group so
  # they describe the same address, which is why city isn't a TEXT_KEY.
  LOCATION_KEYS = %i[ city state county ].freeze
  # Registration date-range filters shared with the roster. Backed by the
  # EventRegistration.registered_between scope (run once as a query), so the same
  # range narrows both pages identically.
  DATE_KEYS = %i[ registered_from registered_to ].freeze
  FILTER_KEYS = (TEXT_KEYS + DROPDOWN_KEYS + PICKER_KEYS + LOCATION_KEYS + DATE_KEYS).uniq.freeze
  # Every key above that is also a registrants-roster param, so the roster's
  # "Send bulk emails" link can carry the active filters straight into the picker
  # (see EventHelper#reminder_recipient_filters). The remaining text keys (name,
  # reg_org, email) exist only here.
  SHARED_ROSTER_KEYS = (DROPDOWN_KEYS + DATE_KEYS + %i[ funder_name comment city ]).freeze

  # Value of the picker-only `inactive` dropdown that puts inactive registrants
  # (cancelled, no show, transferred out) back on the list. Bulk emails leave them
  # out by default — they aren't coming, and a cancelled ticket link is blocked.
  INCLUDE_INACTIVE = "include".freeze

  # True when inactive registrants belong on the bulk-email list: the admin chose
  # to include them, or asked for an inactive status outright via the Attendance
  # filter (which would otherwise match nobody).
  def self.include_inactive?(params)
    params[:inactive] == INCLUDE_INACTIVE ||
      params[:attendance_status].to_s.in?(EventRegistration::INACTIVE_STATUSES)
  end

  def initialize(event_registrations, params, event: nil)
    @event_registrations = event_registrations
    @params = params
    @event = event || event_registrations.first&.event
  end

  def matched_ids
    text_matched = @event_registrations.select { |reg| matches_text?(reg) }.map(&:id).to_set
    text_matched & dropdown_matched_ids & location_matched_ids & topic_matched_ids
  end

  # True when at least one filter is narrowing the list. The view uses this to
  # keep "select all" checked by default and to avoid implying a filter is active
  # when none is.
  def filtering?
    FILTER_KEYS.any? { |key| @params[key].present? }
  end

  private

  def matches_text?(reg)
    matches_name?(reg) &&
      matches_reg_org?(reg) &&
      matches_funder?(reg) &&
      matches_comment?(reg) &&
      matches_email?(reg)
  end

  # Apply the registrants-roster scopes for whichever dropdowns / date-range
  # filters are set, then return the matching ids. With none set this is every
  # registration, so the text-match set passes through unchanged.
  def dropdown_matched_ids
    return all_registration_ids if @event.nil?

    scope = @event.event_registrations
    scope = scope.registered_between(@params[:registered_from], @params[:registered_to])
    scope = scope.attendance_status(@params[:attendance_status]) if @params[:attendance_status].present?
    # Someone who cancelled or didn't show and then transferred out has moved to another
    # event, so that filter alone doesn't email them about this one.
    scope = scope.where.not(status: "transferred_out") if @params[:attendance_status].in?(%w[ cancelled no_show ]) && @params[:inactive] != INCLUDE_INACTIVE
    scope = scope.payment_status(@params[:payment_status]) if @params[:payment_status].present?
    scope = scope.payment_method(@params[:payment_method]) if @params[:payment_method].present?
    scope = scope.ce_status(@params[:ce_status]) if @params[:ce_status].present?
    scope = scope.scholarship_status(@params[:scholarship]) if @params[:scholarship].present?
    scope = scope.comment_status(@params[:comment_status]) if @params[:comment_status].present?
    scope = scope.organization_linking_status(@params[:org_status], @event) if @params[:org_status].present?
    scope = scope.account_status(@params[:account_status]) if @params[:account_status].present?
    scope = scope.submission_status(@params[:submission_status], @event) if @params[:submission_status].present?
    scope.pluck(:id).to_set
  end

  # The City search and the State / County dropdowns, resolved together through
  # EventRegistration.located_in so the same values narrow the roster and the picker
  # identically — and so a registrant working in two states can't match a city from
  # one and the state from the other. City is multi-term, so each term asks for the
  # rows that match it *and* the dropdowns, then the terms are unioned.
  def location_matched_ids
    return all_registration_ids if LOCATION_KEYS.none? { |key| @params[key].present? }

    terms = terms_for(:city)
    return located_in_ids(nil) if terms.empty?
    terms.reduce(Set.new) { |ids, term| ids | located_in_ids(term) }
  end

  def located_in_ids(city)
    EventRegistration.where(id: all_registration_ids.to_a)
      .located_in(on: @event&.start_date, state: @params[:state], county: @params[:county], city: city)
      .pluck(:id)
      .to_set
  end

  # Keeps registrants whose person holds an active subscription to any of the chosen
  # topic subscription lists. With no topic set this is every registration, so it
  # passes the other matches through unchanged.
  def topic_matched_ids
    type_ids = Array(@params[:topic_subscription]).reject(&:blank?).map(&:to_i).to_set
    return all_registration_ids if type_ids.empty?

    @event_registrations.select do |reg|
      reg.registrant.topic_subscriptions.any? do |sub|
        sub.active? && type_ids.include?(sub.topic_subscription_type_id)
      end
    end.map(&:id).to_set
  end

  def matches_name?(reg)
    any_term?(:name) { |term| reg.registrant.full_name.downcase.include?(term) }
  end

  def matches_reg_org?(reg)
    any_term?(:reg_org) do |term|
      reg.organizations.any? { |org| org.name.to_s.downcase.include?(term) }
    end
  end

  # The funder behind a scholarship's grant. Only registrants who hold a
  # scholarship drawn from a grant can match, per the filter label.
  def matches_funder?(reg)
    any_term?(:funder_name) do |term|
      reg.scholarships.any? do |scholarship|
        grant = scholarship.grant
        grant.present? && grant.funder_name.to_s.downcase.include?(term)
      end
    end
  end

  def matches_comment?(reg)
    any_term?(:comment) do |term|
      reg.comments.any? do |comment|
        comment.body.to_s.downcase.include?(term) || comment.topic.to_s.downcase.include?(term)
      end
    end
  end

  # Matches against every email we hold for the registrant (their account email,
  # contact email and secondary email), so a search hits whichever address the
  # admin remembers.
  def matches_email?(reg)
    any_term?(:email) do |term|
      registrant_emails(reg).any? { |email| email.include?(term) }
    end
  end

  def registrant_emails(reg)
    person = reg.registrant
    [ person.preferred_email, person.email, person.email_2, person.user&.email ]
      .compact_blank.map(&:downcase)
  end

  # The grammar every search box in the app shares (ContactSearchable): the words
  # inside an alternative all have to match, and "--" keeps either (e.g.
  # "amy--aisha" keeps both Amy and Aisha). Single hyphens inside a value are
  # preserved. Returns true when no term was typed.
  def any_term?(key)
    tokens = terms_for(key)
    return true if tokens.empty?
    tokens.any? { |token| token.split(/\s+/).all? { |word| yield word } }
  end

  def terms_for(key)
    ContactSearchable.alternatives(@params[key].to_s.downcase)
  end

  def all_registration_ids
    @all_registration_ids ||= @event_registrations.map(&:id).to_set
  end
end
