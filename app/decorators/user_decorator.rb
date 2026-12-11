class UserDecorator < ApplicationDecorator
  def page_title_label
    person ? person.decorate.page_title_label : email
  end

  def title
    name
  end

  def detail(length: nil) # arg needed for idea_submission_fyi mailer
    email
  end

  def default_display_image
    return person.avatar if person&.avatar&.attached?
    "missing.png"
  end

  # Two-letter stamp for the author chip on a comment row — the linked person's
  # first/last initials, falling back to the account name's words.
  def initials
    return "#{person.first_name.to_s.first}#{person.last_name.to_s.first}".upcase if person

    name.to_s.split.map(&:first).join.upcase.presence
  end

  def full_name
    return unless user
    if first_name.empty?
      email
    else
      "#{first_name} #{last_name}"
    end
  end

  # Why this login can't sign in — empty when it can.
  def access_statuses
    [ ("Inactive" if inactive?), ("Locked" if locked_at.present?), ("Unconfirmed" if confirmed_at.nil?) ].compact
  end

  # What staff must undo before this login can sign in; confirming is the invite's job.
  def sign_in_blocks
    [ ("deactivated" if inactive?), ("locked" if locked_at.present?) ].compact
  end

  def search_label_with_status
    { id: id, label: [ full_name_with_email, access_statuses.join(", ").presence ].compact.join(" · ") }
  end

  def last_logged_in
    return "never" unless last_sign_in_at
    "#{h.time_ago_in_words(last_sign_in_at)} ago"
  end

  def last_login_label
    return "Never logged in" unless last_sign_in_at

    "Last logged in #{last_sign_in_at.strftime("%b %-d, %Y")}"
  end

  def access_granted_at
    roles.select { |role| role.ended_at.nil? && %w[basic member super_admin].include?(role.role) }
         .map(&:granted_at).compact.min
  end

  def access_label
    "Access granted #{access_granted_at.strftime("%b %-d, %Y")}" if access_granted_at
  end

  Milestone = Data.define(:label, :date, :detail, :state, :key) do
    def initialize(key: nil, **) = super
  end

  ACCOUNT_MILESTONES = [
    [ "Created", "Created", :created_at ],
    [ "Access granted", "No access yet", :access_granted_at ],
    [ "Confirmed", "Not confirmed yet", :confirmed_at ],
    [ "Current login", "No logins yet", :latest_sign_in_at ]
  ].freeze

  MILESTONE_TEXT_CLASSES = {
    reached: "text-gray-700",
    pending: "text-gray-400",
    locked: "text-red-700",
    inactive: "text-gray-500",
    admin_granted: "text-gray-700",
    admin_revoked: "text-gray-500"
  }.freeze

  ADMIN_CHANGE_LABELS = { "auth.admin_granted" => "Made admin", "auth.admin_revoked" => "Admin removed" }.freeze

  # A later step implies the earlier ones, except access: a confirmed account can
  # still be waiting for an admin to grant basic access.
  def account_milestones
    dates = ACCOUNT_MILESTONES.map { |_, _, attribute| public_send(attribute) }
    states = ACCOUNT_MILESTONES.each_with_index.map do |(_, _, attribute), index|
      if attribute == :access_granted_at
        if basic_revoked_at.present? && access_granted_at.nil?
          :admin_revoked
        elsif access_granted_at.present?
          :reached
        else
          :pending
        end
      else
        dates.drop(index).any?(&:present?) ? :reached : :pending
      end
    end

    ACCOUNT_MILESTONES.each_with_index.map do |(reached_label, pending_label, attribute), index|
      state = states[index]
      label = state == :admin_revoked ? "Access revoked" : (state == :reached ? reached_label : pending_label)
      date = state == :admin_revoked ? basic_revoked_at : dates[index]
      detail = milestone_detail_for(state, index)
      Milestone.new(label:, date: short_date(date), detail:, state:, key: attribute)
    end
  end

  # Admin grants and removals slot in by date among the reached steps, ahead of a Locked or Inactive stop.
  def account_timeline
    times = ACCOUNT_MILESTONES.map { |_, _, attribute| public_send(attribute) }
    times[1] = basic_revoked_at if basic_revoked_at.present? && access_granted_at.nil?
    steps = account_milestones.zip(times)
    admin_changes.each do |event|
      index = steps.index { |step, time| step.state == :pending || time&.after?(event.time) } || steps.size
      steps.insert(index, [ admin_change_milestone(event), event.time ])
    end
    [ *steps.map(&:first), account_stop ].compact
  end

  def admin_changes
    @admin_changes ||= Ahoy::Event.where(name: ADMIN_CHANGE_LABELS.keys, resource_type: "User", resource_id: id)
      .includes(:user).order(:time).to_a
  end

  def locked_by_failed_logins?
    locked_at.present? && failed_attempts >= Devise.maximum_attempts
  end

  def account_stop
    return Milestone.new(label: "Inactive", date: nil, detail: "By staff", state: :inactive) if inactive?
    return unless locked_at

    Milestone.new(label: "Locked", date: short_date(locked_at), detail: lock_reason, state: :locked)
  end

  AMBER_BADGE = "bg-amber-50 text-amber-700 border-amber-200".freeze

  ACCOUNT_STATES = {
    inactive: { label: "Inactive", icon: "fa-solid fa-ban", classes: "bg-gray-50 text-gray-600 border-gray-200" },
    locked: { label: "Locked", icon: "fa-solid fa-lock", classes: "bg-red-50 text-red-700 border-red-200" },
    no_access: { label: "No access", icon: "fa-solid fa-envelope", classes: AMBER_BADGE },
    never_logged_in: { label: "No logins yet", icon: "fa-solid fa-hourglass-half", classes: AMBER_BADGE },
    active: { label: "Active", icon: "fa-solid fa-circle-check", classes: "bg-green-50 text-green-700 border-green-200" }
  }.freeze

  # Unfinished setup, then whatever blocks the login (Inactive or Locked), each its own
  # row: unlocking a never-invited account still leaves it unable to log in.
  def account_states
    setup = if access_granted_at.nil? then :no_access elsif latest_sign_in_at.nil? then :never_logged_in end
    blocked = if inactive? then :inactive elsif locked_at then :locked end
    [ setup, blocked ].compact.presence || [ :active ]
  end

  def account_state_badge(state)
    h.render "shared/badge", **ACCOUNT_STATES.fetch(state)
  end

  def account_state_detail(state)
    case state
    when :inactive then "Deactivated by staff"
    when :locked then "#{lock_reason} · #{short_date(locked_at)}"
    when :no_access then created_at ? "Created #{short_date(created_at)}" : "No access granted"
    when :never_logged_in then "Access granted #{short_date(access_granted_at)}"
    else "Last login #{short_date(latest_sign_in_at)}"
    end
  end

  # Legacy admins predate Ahoy tracking, so the grant may have no event.
  def admin_granted_event
    return @admin_granted_event if defined?(@admin_granted_event)

    @admin_granted_event = Ahoy::Event.where(name: "auth.admin_granted", resource_type: "User", resource_id: id)
      .includes(:user).order(time: :desc).first
  end

  def admin_detail
    event = admin_granted_event
    return "Date not recorded" unless event

    return "Granted #{short_date(event.time)}" unless event.user

    "By #{event.user.full_name} · #{short_date(event.time)}"
  end

  def header_badges
    states = [ (:inactive if inactive?), (:locked if locked_at) ].compact
    badges = states.map { |state| h.render("shared/badge", **ACCOUNT_STATES.fetch(state)) }
    h.safe_join([ (admin_badge if super_user?), *badges ].compact)
  end

  def admin_badge(extra: nil)
    h.render "shared/badge", label: "Admin", icon: "fa-solid fa-user-shield",
             classes: "bg-blue-50 text-blue-700 border-blue-200", extra:
  end

  def email_change_note(extra: nil)
    return if unconfirmed_email.blank?

    h.tag.span(class: "inline-flex items-center gap-1.5 text-xs text-amber-700 #{extra}".strip) do
      h.safe_join([ h.tag.i(class: "fa-solid fa-triangle-exclamation"), "Email change pending: #{unconfirmed_email}" ])
    end
  end

  def milestone_text_classes(milestone)
    MILESTONE_TEXT_CLASSES.fetch(milestone.state)
  end

  def latest_sign_in_at
    current_sign_in_at || last_sign_in_at
  end

  def display_primary_address
    primary_address == 1 ? "work" : "home"
  end

  private

  def milestone_detail(index)
    case ACCOUNT_MILESTONES[index].last
    when :created_at then created_by && "By #{created_by.full_name}"
    when :latest_sign_in_at then h.pluralize(sign_in_count, "login") if sign_in_count.positive?
    end
  end

  def milestone_detail_for(state, index)
    if state == :admin_revoked
      basic_revoked_by && "By #{basic_revoked_by.full_name}"
    elsif state == :reached
      milestone_detail(index)
    end
  end

  def admin_change_milestone(event)
    state = event.name == "auth.admin_granted" ? :admin_granted : :admin_revoked
    Milestone.new(label: ADMIN_CHANGE_LABELS.fetch(event.name), date: short_date(event.time),
                  detail: event.user && "By #{event.user.full_name}", state:)
  end

  def lock_reason
    return "#{failed_attempts} failed logins" if locked_by_failed_logins?

    locker = lock_event&.user
    locker ? "By #{locker.full_name}" : "By staff"
  end

  def lock_event
    return @lock_event if defined?(@lock_event)

    @lock_event = Ahoy::Event.where(name: "auth.account_locked", resource_type: "User", resource_id: id)
      .includes(:user).order(time: :desc).first
  end

  def short_date(time)
    time&.strftime("%b %-d, %Y")
  end
end
