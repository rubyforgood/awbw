# Reconstructs everything one form submission changed across records, read back
# from the Ahoy lifecycle events each write already emits (stamped with the
# submission id by the registration flow). Groups the changes by the record they
# happened to and labels each with what actually happened to it — added, removed,
# replaced, or filled (a blank) — for the admin "what this submission changed" page.
class FormSubmissionChanges
  # The records whose changes are worth surfacing. Bookkeeping rows a submission
  # also touches (the submission, its answers, the registration link) are noise here.
  RELEVANT_TYPES = %w[Person Organization Address ContactMethod Affiliation ProfessionalLicense SectorableItem CategorizableItem].freeze
  # Tag rows: their changes read as the tag they applied, under the record tagged.
  TAG_TYPES = %w[SectorableItem CategorizableItem].freeze
  TAG_OUTCOMES = { "create" => "Added", "destroy" => "Removed", "update" => "Changed" }.freeze
  GROUP_ORDER = %w[Person Organization Affiliation].freeze
  IGNORED_ATTRIBUTES = %w[id created_at updated_at slug locality].freeze
  # Friendlier than humanizing the raw column (e.g. "value" on a phone contact).
  ATTRIBUTE_LABELS = {
    "website_url" => "Website", "organization_type" => "Type",
    "value" => "Phone", "racial_ethnic_identity" => "Racial / ethnic identity",
    "zip_code" => "ZIP", "street_address" => "Street address",
    "anonymous_contributions" => "Content sharing", "display_name_preference" => "Display name",
    **Person::PROFILE_VISIBILITY_LABELS
  }.freeze
  # Columns whose bare name is ambiguous across records (a phone has a "kind" too).
  TYPE_ATTRIBUTE_LABELS = {
    "Affiliation" => { "organization_address_id" => "Organization address" },
    "ProfessionalLicense" => { "kind" => "License type", "number" => "License number", "expires_on" => "License expiry" }
  }.freeze

  # Columns whose stored value is a code (a boolean, an enum key), mapped to the
  # wording the person actually chose so the page doesn't read "true".
  VALUE_LABELS = {
    "anonymous_contributions" => Person::ANONYMOUS_CONTRIBUTIONS_OPTIONS,
    "display_name_preference" => Person::DISPLAY_NAME_PREFERENCE_LABELS,
    **Person::PROFILE_VISIBILITY_LABELS.keys.index_with { Person::PROFILE_VISIBILITY_OPTIONS },
    "primary" => { true => "Yes", false => "No" },
    "inactive" => { true => "Yes", false => "No" }
  }.freeze

  # Columns holding an Address id, shown as that address.
  ADDRESS_REFERENCES = %w[organization_address_id address_id].freeze

  # Sub-record attributes edit a section of the owner's edit page rather than a
  # single input; own-record columns anchor to their form input (person_<attr> /
  # organization_<attr>), so a change row can deep-link to where it's edited.
  SECTION_ANCHORS = { "Address" => "addresses", "ContactMethod" => "phones", "ProfessionalLicense" => "professional-licenses" }.freeze

  # Rows whose changes group under the record they belong to, keyed to that owner's polymorphic prefix.
  OWNER_PREFIXES = {
    "SectorableItem" => "sectorable", "CategorizableItem" => "categorizable",
    "Address" => "addressable", "ContactMethod" => "contactable"
  }.freeze

  # via_link: written while an admin linked an organization (not by the form itself).
  Change = Struct.new(:outcome, :label, :value, :previous_value, :anchor, :via_link, :note, keyword_init: true)
  Group = Struct.new(:record_type, :record_id, :title, :changes, keyword_init: true)

  def initialize(form_submission)
    @form_submission = form_submission
  end

  def groups
    @groups ||= relevant_events
      .group_by { |event| owner_key(event) }
      .filter_map { |(type, id), events| build_group(type, id, events) }
      .reject { |group| group.changes.empty? }
      .sort_by { |group| [ GROUP_ORDER.index(group.record_type) || GROUP_ORDER.size, group.title.to_s ] }
  end

  # A submission "changed" a value when it edited a record that already existed —
  # a value replaced, or a blank filled, on that record (both come from an update
  # event), or a tag that was on file removed or reassigned — or when it added an
  # organization to the database through the linking flow (a created org). A
  # person's own new records and added tags are the submission's own data, not
  # edits, so they stay out. (This is why linking an org that wasn't a clean match
  # can raise the count: the fill lands on the org, and creating one shows the org
  # itself.)
  NOT_APPLIED = "Not applied".freeze
  EDIT_OUTCOMES = [ "Replaced", "Filled", "Removed", "Changed", NOT_APPLIED ].freeze

  def edited_groups
    groups.filter_map do |group|
      edits = group.changes.select { |change| edit?(change, group) }
      Group.new(record_type: group.record_type, record_id: group.record_id, title: group.title, changes: edits) if edits.any?
    end
  end

  def edited_count
    edited_groups.sum { |group| group.changes.size }
  end

  def edited?
    edited_count.positive?
  end

  # What this submission wrote onto one organization (its own columns and its
  # addresses), for the linking page's "filled from this submission" note. Leaves
  # out the org's own creation — the card already shows the org.
  def organization_edits(organization)
    group = edited_groups.find { |g| g.record_type == "Organization" && g.record_id.to_s == organization.id.to_s }
    return [] unless group

    group.changes.reject { |change| change.outcome == "Added" && change.label == "Organization" }
  end

  private

  def relevant_events
    Ahoy::Event
      .where("properties->>'$.#{Analytics::LifecycleBuffer::FORM_SUBMISSION_KEY}' = ?", @form_submission.id.to_s)
      .order(:time, :id)
      .select { |event| event.properties["resource_type"].in?(RELEVANT_TYPES) }
  end

  # A tag, address, or phone belongs to the person/organization it hangs off, so
  # its changes group under that owner; one whose owner can't be found (the row
  # is gone) groups under itself. Everything else owns its own changes.
  def owner_key(event)
    props = event.properties
    own_key = [ props["resource_type"], props["resource_id"] ]
    prefix = OWNER_PREFIXES[props["resource_type"]]
    return own_key unless prefix

    attributes = row_attributes(event)
    owner_key = [ attributes["#{prefix}_type"], attributes["#{prefix}_id"] ]
    owner_key.all?(&:present?) ? owner_key : own_key
  end

  # A row's own columns. A create or destroy event snapshots them; an update
  # (a phone edited, a primary flag flipped) carries only the changed columns,
  # so the row itself supplies the rest.
  def row_attributes(event)
    @row_attributes ||= {}
    @row_attributes[event.id] ||= event.properties["attributes"].presence || live_row_attributes(event)
  end

  def live_row_attributes(event)
    props = event.properties
    props["resource_type"].safe_constantize&.find_by(id: props["resource_id"])&.attributes || {}
  end

  def build_group(type, id, events)
    changes = events.flat_map { |event| changes_for(event) }.compact
    Group.new(record_type: type, record_id: id, title: owner_title(type, id), changes: changes)
  end

  # A created org (or the fill on an existing one) reads as a change; a new
  # person/record or a tag is the submission's own data, not an edit.
  def edit?(change, group)
    EDIT_OUTCOMES.include?(change.outcome) || (change.outcome == "Added" && group.record_type == "Organization")
  end

  def changes_for(event)
    via_link = event.properties["source"] == OrganizationServices::LinkSubmittedOrganization::CHANGE_SOURCE
    event_changes(event).each { |change| change.via_link = via_link }
  end

  def event_changes(event)
    action = event.name.split(".").first
    props = event.properties

    return not_applied_changes(props["not_applied"], event) if action == "not_applied"
    return [ tag_change(action, event) ] if props["resource_type"].in?(TAG_TYPES)
    return attribute_changes(props["changes"], event) if props["changes"].present?
    return [ record_change(action, event) ] if action.in?(%w[create destroy])

    []
  end

  def attribute_changes(changes, event)
    resource_type = event.properties["resource_type"]
    changes.except(*IGNORED_ATTRIBUTES).filter_map do |attribute, before_after|
      before, after = before_after.values_at("before", "after")
      coded = VALUE_LABELS[attribute]
      next if after.blank? && before.blank? && coded.nil?

      Change.new(
        outcome: replaced?(before, coded) ? "Replaced" : "Filled",
        label: attribute_label(attribute, event),
        value: display_value(after, coded, attribute),
        previous_value: display_value(before, coded, attribute),
        anchor: anchor_for(resource_type, attribute),
        note: event.properties["note"]
      )
    end
  end

  def not_applied_changes(entries, event)
    entries.to_h.map do |attribute, entry|
      Change.new(outcome: NOT_APPLIED, label: attribute_label(attribute, event), value: entry["submitted"],
                 note: entry["reason"], anchor: anchor_for(event.properties["resource_type"], attribute))
    end
  end

  # An address field under an org/person says which of its addresses it's on.
  def attribute_label(attribute, event)
    resource_type = event.properties["resource_type"]
    label = TYPE_ATTRIBUTE_LABELS.dig(resource_type, attribute) || ATTRIBUTE_LABELS[attribute] || attribute.humanize
    return label unless resource_type == "Address"

    address = Address.find_by(id: event.properties["resource_id"])
    address ? "#{label} (#{address.name.squish})" : label
  end

  # On a coded column `false` is a choice, not an empty column, so whether
  # something was there before is a nil check rather than a blank check.
  def replaced?(before, coded)
    coded ? !before.nil? : before.present?
  end

  # Own-record columns anchor to their form input (person_racial_ethnic_identity,
  # organization_website_url); sub-records anchor to their section on the owner's
  # edit page (addresses, contact-methods).
  def anchor_for(resource_type, attribute)
    SECTION_ANCHORS[resource_type] || "#{resource_type.underscore}_#{attribute}"
  end

  def tag_change(action, event)
    attributes = row_attributes(event)
    if event.properties["resource_type"] == "SectorableItem"
      name = Sector.find_by(id: attributes["sector_id"])&.name
      kind = "sector"
    else
      name = Category.find_by(id: attributes["category_id"])&.name
      kind = "age group"
    end
    # A flip says which way it went; an added or removed tag only calls out a
    # primary, since "additional" is the unremarkable case.
    suffix = if action == "update"
      event.properties.dig("changes", "is_primary", "after") ? " (now primary)" : " (no longer primary)"
    else
      attributes["is_primary"] ? " (primary)" : ""
    end
    Change.new(outcome: TAG_OUTCOMES.fetch(action, "Changed"), label: kind.humanize, value: "#{name}#{suffix}")
  end

  def record_change(action, event)
    primary = action == "create" && row_attributes(event)["primary"] ? " (primary)" : ""
    Change.new(
      outcome: action == "destroy" ? "Removed" : "Added",
      label: event.properties["resource_type"].underscore.humanize,
      value: "#{event.properties["resource_title"]}#{primary}"
    )
  end

  def owner_title(type, id)
    return type.to_s if id.blank?

    record = type.safe_constantize&.find_by(id: id)
    return "#{record.display_title} at #{record.organization&.name}" if record.is_a?(Affiliation)

    record&.try(:full_name).presence || record&.try(:name).presence || "#{type} ##{id}"
  end

  def display_value(value, coded = nil, attribute = nil)
    return coded.fetch(value, value) if coded
    return Address.find_by(id: value)&.name&.squish || value if attribute.in?(ADDRESS_REFERENCES) && value.present?

    value.is_a?(Array) ? value.join(", ") : value
  end
end
