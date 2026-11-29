module Ahoy
  class EventDecorator < ApplicationDecorator
    # Already surfaced in their own table columns, so redundant inside the details cell.
    REDUNDANT_KEYS = %w[resource_type resource_id resource_title].freeze

    # Lifecycle payloads store times as ISO-8601 strings; show them as a reader would.
    ISO_TIMESTAMP = /\A\d{4}-\d{2}-\d{2}T\d{2}:\d{2}/

    # An auth event names the acting user twice (record_* duplicates resource_*) and
    # carries an updated_by that's always that same actor — all noise beside the
    # headline, so leave them out of a login's details.
    AUTH_REDUNDANT_KEYS = %w[record_id record_type updated_by_id].freeze

    # Fields that title the record they belong to, in the order they should lead.
    HEADING_KEYS = %w[topic title name subject].freeze

    # Plain-language chips for the raw "action.resource" event name, so a
    # non-technical reader sees "New" / "Edit" instead of "create." / "update.".
    # Colored ones flag record changes; everything else reads gray. Class literals
    # live here (decorators are Tailwind-scanned) so the chip generates.
    ACTION_CHIPS = {
      "create"      => { label: "New",      classes: "bg-blue-100 text-blue-800" },
      "update"      => { label: "Edit",     classes: "bg-green-100 text-green-800" },
      "destroy"     => { label: "Delete",   classes: "bg-red-100 text-red-800" },
      "autochange"  => { label: "Auto",     classes: "bg-gray-100 text-gray-600" },
      "view"        => { label: "View",     classes: "bg-gray-100 text-gray-600" },
      "print"       => { label: "Print",    classes: "bg-gray-100 text-gray-600" },
      "download"    => { label: "Download", classes: "bg-gray-100 text-gray-600" },
      "search"      => { label: "Search",   classes: "bg-gray-100 text-gray-600" },
      "search_zero" => { label: "Search",   classes: "bg-gray-100 text-gray-600" },
      "filter"      => { label: "Filter",   classes: "bg-gray-100 text-gray-600" },
      "auth"        => { label: "Account",  classes: "bg-gray-100 text-gray-600" },
      "dedupe"      => { label: "Merge",    classes: "bg-gray-100 text-gray-600" }
    }.freeze
    DEFAULT_CHIP_CLASSES = "bg-gray-100 text-gray-600".freeze

    # Record-less "view.<page>" events (view.tags, view.comments, view.admin.data_health)
    # aren't tied to a record, so resource_link can't resolve them — but they still went
    # somewhere. Map the resource half of the name to the page it logged so the whole row
    # links there (see activity_path). A value is a lambda taking the view helper and the
    # event's properties hash.
    PAGE_LINKS = {
      "tags"                               => ->(h, _p) { h.tags_path },
      "taggings"                           => ->(h, _p) { h.taggings_path },
      "comments"                           => ->(h, _p) { h.comments_path },
      "notifications"                      => ->(h, _p) { h.notifications_path },
      "bulk_payments"                      => ->(h, _p) { h.bulk_payments_path },
      "admin.data_health"                  => ->(h, _p) { h.admin_data_health_path },
      "person_all_comments"                => ->(h, p) { h.all_comments_person_path(p["person_id"]) },
      "person_comments_and_communications" => ->(h, p) { h.comments_and_communications_path(person_id: p["person_id"]) }
    }.freeze
    private_constant :PAGE_LINKS

    # Event report/detail pages logged as "events.<action>" (view.events.reports,
    # view.events.roster, …). Only these GET pages get linked — action events like
    # events.send_reminder are POST-only and have no page to open. Collection reports
    # carry no event_id; per-event pages do.
    EVENT_PAGE_ACTIONS = %w[
      dashboard attendance registrants roster onboarding staff recipients
      bulk_payments reconcile_affiliations revenue participation reports
      scholarships program_statuses attendees signins templates_gallery
    ].freeze
    private_constant :EVENT_PAGE_ACTIONS

    # The raw action prefixes a plain-language chip word maps to, so the activity
    # search can match what the reader sees: "new" finds create events, "search"
    # finds both search and search_zero. Empty for a word that isn't a chip label.
    def self.action_keys_for_label(term)
      ACTION_CHIPS.select { |_action, chip| chip[:label].casecmp?(term) }.keys
    end

    def comment?
      object.resource_type == "Comment"
    end

    # { label:, classes: } for the leading action chip.
    def activity_chip
      ACTION_CHIPS[action_key] || { label: action_key.humanize, classes: DEFAULT_CHIP_CLASSES }
    end

    # The resource half of the event name, humanized: "workshop_variation" reads
    # "Workshop variation", "account_deactivated" reads "Account deactivated".
    def activity_resource_label
      name_resource_part.to_s.humanize
    end

    # The event's own resource, linked to its edit page so an admin can jump
    # straight there from the timeline. A comment instead points at the record it
    # was left on (the affiliation, scholarship, profile) — that's what an admin
    # reads it by, not the comment's own id. Title comes from properties; the
    # record resolves through the page cache (Analytics::EventReferenceLoader).
    # Returns nil when there's no title; :path is nil when the record is gone or
    # has no editable route (rendered as plain text).
    def resource_link
      @resource_link = compute_resource_link unless defined?(@resource_link)
      @resource_link
    end

    # The URL the whole Activity cell links to: the record's edit/show page for a
    # record-backed event, or the index/report page for a record-less view event.
    def activity_path
      resource_link&.dig(:path) || page_path
    end

    # The record a comment was left on, labeled and linked. Reuses the same
    # record-specific labels as direct events, falling back to the shared comment
    # feed helper (CommentsHelper) so the two never drift.
    def commentable_link(commentable = comment.commentable)
      custom_resource_link(commentable) ||
        { text: h.commentable_label(commentable), path: h.record_edit_path(commentable) }
    end

    def comment_flagged?
      comment&.flagged? || false
    end

    # A deleted comment rebuilt from its destroy snapshot, for read-only display.
    # A deleted parent reads as its type ("Affiliation (deleted)"), unlinked.
    def deleted_comment
      attributes = properties_hash["attributes"].to_h
      author = find_referenced_record("User", attributes["created_by_id"])
      {
        topic: attributes["topic"].presence,
        body: attributes["body"].presence,
        author_name: author&.full_name || "System",
        deleted_by_name: object.user&.full_name || "System",
        deleted_at: object.time&.strftime("%-m/%-d/%Y %-I:%M %p"),
        parent_link: deleted_comment_parent_link
      }
    end

    # A comment's topic + body, read from the record so it shows in Details
    # regardless of how the body was captured in properties. nil for non-comments
    # and for a comment with nothing to show (e.g. a since-deleted record).
    def comment_note
      return nil unless comment

      note = { topic: comment.topic.presence, body: comment.body.presence }
      note.values.any? ? note : nil
    end

    # Everything the dedicated columns don't already show.
    def extra_properties
      keys = auth? ? REDUNDANT_KEYS + AUTH_REDUNDANT_KEYS : REDUNDANT_KEYS
      properties_hash.except(*keys)
    end

    def auth?
      object.name.to_s.start_with?("auth.")
    end

    def extra_details?
      extra_properties.present?
    end

    # Whether the Details block has anything to show (so the merged Activity cell
    # can skip the empty-dash placeholder).
    def details?
      comment_note.present? || extra_details?
    end

    def changes?
      change_diffs.is_a?(Hash) && change_diffs.present?
    end

    # Field-level before/after diffs for update events, humanized for a
    # non-technical reader: [{ field:, before:, after: }, ...]. A swapped
    # polymorphic parent (a moved comment) reads as one row naming and linking
    # both records: [{ field:, before:, after:, before_path:, after_path: }].
    def changes_summary
      return [] unless changes?

      moves = Analytics::EventReferenceLoader.polymorphic_changes(object.resource_type, change_diffs, resource_record)
      references = Analytics::EventReferenceLoader.belongs_to_changes(object.resource_type, change_diffs)
      change_diffs.filter_map do |field, diff|
        name = field.to_s.delete_suffix("_id")
        next moved_parent_change(name, *moves[name]) if moves.key?(name)
        next reference_change(name, *references[name]) if references.key?(name)
        next if moves.key?(field.to_s.delete_suffix("_type"))

        diff = {} unless diff.is_a?(Hash)
        next if blank_change?(diff)

        {
          field: field.to_s.humanize,
          before: display_value(diff["before"]),
          after: display_value(diff["after"])
        }
      end
    end

    # Every non-change extra property flattened into compact, humanized rows for
    # inline display. Row shapes:
    #   { label:, value:, depth: }                  plain label/value (value nil = header)
    #   { label:, action:, link: { text:, path: }, depth: }  record reference (linked)
    # Lists of named entities (filter sectors/categories) collapse onto one line;
    # record references (association changes, associated records) become links to
    # the record's show page so admins can jump straight to it.
    def detail_rows
      rows = extra_properties.except("changes", Analytics::LifecycleBuffer::FORM_SUBMISSION_KEY,
                                      Analytics::LifecycleBuffer::PROFILE_CHANGE_REQUEST_KEY)
      [ change_request_row, form_submission_row, *(flatten_rows(rows) if rows.present?) ].compact
    end

    private

    # The approved change request that made this change, linked to its card in the admin queue.
    def change_request_row
      id = properties_hash[Analytics::LifecycleBuffer::PROFILE_CHANGE_REQUEST_KEY]
      return if id.blank?

      request = find_referenced_record("ProfileChangeRequest", id)
      { label: "From change request", depth: 0,
        link: { text: request&.decorate&.requester_summary || "Change request ##{id}", path: change_request_path(request) } }
    end

    # The queue filtered to that person and status, scrolled to the card and
    # highlighting it (the queue renders the card up front for a highlight link).
    def change_request_path(request)
      return nil unless request

      h.profile_change_requests_path(status: request.status, person_id: request.person_id,
                                     highlight: request.id, anchor: h.dom_id(request),
                                     **return_to_params)
    end

    # Hands the queue's eyebrow its way back to the change log this row was read in:
    # which log (context[:return_to], set by the views that render one) and this row,
    # whose resource the destination reads for where exactly to return to.
    def return_to_params
      origin = context[:return_to]
      return {} if origin.blank?

      { return_to: origin, return_activity: object.id }
    end

    def compute_resource_link
      commentable = comment&.commentable || deleted_commentable
      return commentable_link(commentable) if commentable
      return story_share_menu_link if story_share_menu?

      record = find_referenced_record(object.resource_type, object.resource_id)
      custom = custom_resource_link(record)
      return custom if custom

      title = properties_hash["resource_title"]
      return nil if title.blank?

      { text: title, path: edit_path_for(record) }
    end

    # The page a record-less view event went to (index/report pages), or nil.
    # Guarded so a renamed route degrades to a plain-text row rather than 500-ing
    # the activity frame.
    def page_path
      builder = PAGE_LINKS[name_resource_part]
      return builder.call(h, properties_hash) if builder

      events_page_path
    rescue StandardError
      nil
    end

    # events.<action> → the matching event report/page path. Per-event pages take
    # the event_id from properties; a collection report scoped to one event keeps
    # it as a filter query param so the link reopens the same view.
    def events_page_path
      prefix, action = name_resource_part.to_s.split(".", 2)
      return nil unless prefix == "events" && EVENT_PAGE_ACTIONS.include?(action)

      event_id = properties_hash["event_id"].presence
      member = "#{action}_event_path"
      return h.public_send(member, event_id) if event_id && h.respond_to?(member)

      collection = "#{action}_events_path"
      return nil unless h.respond_to?(collection)

      event_id ? h.public_send(collection, event_id: event_id) : h.public_send(collection)
    end

    def name_resource_part
      object.name.to_s.split(".", 2)[1]
    end

    def action_key
      object.name.to_s.split(".", 2).first.to_s
    end

    # Story Share menu events curate the portal nav, not the underlying
    # sector/category, so they link to the curation page rather than the
    # record's edit form. The name stays the featured record's title.
    def story_share_menu?
      object.name.to_s.end_with?(".story_share_menu")
    end

    def story_share_menu_link
      { text: properties_hash["resource_title"].presence || "Story share menu",
        path: h.story_share_admin_path }
    end

    # A deleted comment's parent, read from the destroy snapshot — the parent
    # usually outlives the comment, so the row can still point at it.
    def deleted_commentable
      return nil unless comment?

      type, id = Analytics::EventReferenceLoader.polymorphic_references(properties_hash["attributes"].to_h)["commentable"]
      find_referenced_record(type, id) if type
    end

    def deleted_comment_parent_link
      parent = deleted_commentable
      return commentable_link(parent) if parent

      type, = Analytics::EventReferenceLoader.polymorphic_references(properties_hash["attributes"].to_h)["commentable"]
      { text: "#{type.to_s.underscore.humanize} (deleted)", path: nil }
    end

    # The Comment this event is about, from the page cache (no extra query); nil
    # for non-comment events.
    def comment
      return nil unless object.resource_type == "Comment"

      @comment ||= find_referenced_record("Comment", object.resource_id)
    end

    # Record types that read better as a composed label than as their raw
    # resource_title. Returns a { text:, path: } link, or nil to use the default
    # (resource_title for events, commentable_label for comments). A payment
    # points at what it's allocated to, not the payment row.
    def custom_resource_link(record)
      case record
      when Person
        { text: record.full_name.strip.presence || h.commentable_label(record), path: edit_path_for(record) }
      when User
        name = record.full_name.presence || h.commentable_label(record)
        { text: "#{name} (user)", path: show_path_for(record) }
      when Affiliation
        { text: [ record.display_title.presence, record.organization&.name, affiliation_dates(record) ].compact.join(" · "),
          path: edit_path_for(record) }
      when EventRegistration
        span = [ record.event&.title, record.event&.start_date&.strftime("%b'%y") ].compact.join(" · ")
        { text: span.present? ? "Registration: #{span}" : "Registration", path: edit_path_for(record) }
      when Scholarship
        headline = [ h.dollars_from_cents(record.amount_cents), record.grant&.name ].compact.join(" ")
        { text: [ headline.presence, record.grant&.funder_name ].compact.join(" · "),
          path: edit_path_for(record) }
      when ContinuingEducationRegistration
        { text: [ ce_hours_label(record), record.professional_license&.name ].compact.join(" · "),
          path: edit_path_for(record) }
      when Payment
        payment_allocation_link(record)
      end
    end

    # "13 hours" / "1 hour", dropping a trailing .0 on whole-number hours.
    def ce_hours_label(ce_registration)
      hours = ce_registration.hours
      hours = hours.to_i if hours == hours.to_i
      h.pluralize(hours, "hour")
    end

    # An affiliation's span: "Aug'25 - Feb'26", or "Aug'25 - present" while active.
    # nil when it has no start date to anchor the range.
    def affiliation_dates(affiliation)
      return nil unless affiliation.start_date

      finish = affiliation.end_date&.strftime("%b'%y") || "present"
      "#{affiliation.start_date.strftime("%b'%y")} - #{finish}"
    end

    # A payment reads as what it paid for — its allocations' targets (an event
    # registration, a scholarship). nil (default label) when nothing's allocated.
    def payment_allocation_link(payment)
      allocatables = payment.allocations.map(&:allocatable).compact
      return nil if allocatables.empty?

      descriptor = h.allocatable_descriptor(allocatables.first)
      text = descriptor[:title]
      text = "#{text} +#{allocatables.size - 1} more" if allocatables.size > 1
      { text: text, path: descriptor[:path] }
    end

    # Prefer the record's edit page (the point of the link), falling back to its
    # show page, then to nothing when neither route exists.
    def edit_path_for(record)
      return nil unless record

      h.edit_polymorphic_path(record)
    rescue StandardError
      show_path_for(record)
    end

    def properties_hash
      object.properties || {}
    end

    def change_diffs
      properties_hash["changes"]
    end

    def flatten_rows(value, label = nil, depth = 0)
      case value
      when Hash then hash_rows(value, label, depth)
      when Array then array_rows(value, label, depth)
      else [ { label: label, value: display_value(value), depth: depth } ]
      end
    end

    def hash_rows(hash, label, depth)
      return reference_rows(label, hash, depth) if reference?(hash)
      return [ { label: label, value: "(empty)", depth: depth } ] if hash.empty?

      rows = label ? [ { label: label, value: nil, depth: depth } ] : []
      child_depth = label ? depth + 1 : depth
      polymorphics = Analytics::EventReferenceLoader.polymorphic_references(hash)
      heading_first(hash).each do |key, val|
        next if polymorphics.key?(key.to_s.delete_suffix("_type"))

        if (reference = polymorphics[key.to_s.delete_suffix("_id")])
          rows << polymorphic_row(key.to_s.delete_suffix("_id"), *reference, child_depth)
          next
        end

        child_rows = flatten_rows(val, humanize_key(key), child_depth)
        child_rows.first[:emphasis] = true if HEADING_KEYS.include?(key.to_s) && child_rows.one?
        rows.concat(child_rows)
      end
      rows
    end

    # A polymorphic parent (a comment's commentable) as one row linked to the
    # record, which often still exists after the child was deleted.
    def polymorphic_row(name, type, id, depth)
      { label: humanize_key(name), depth: depth, link: parent_link(type, id) }
    end

    def moved_parent_change(name, before, after)
      from = parent_link(*before)
      to = parent_link(*after)
      { field: humanize_key(name), before: from[:text], after: to[:text], before_path: from[:path], after_path: to[:path] }
    end

    def reference_change(name, type, before_id, after_id)
      from = before_id.present? ? parent_link(type, before_id) : { text: "(empty)" }
      to = after_id.present? ? parent_link(type, after_id) : { text: "(empty)" }
      { field: humanize_key(name), before: from[:text], after: to[:text], before_path: from[:path], after_path: to[:path] }
    end

    def parent_link(type, id)
      record = find_referenced_record(type, id)
      text = custom_resource_link(record)&.dig(:text).presence || safe_label(record) || "#{type} ##{id}"
      { text: text, path: edit_path_for(record) }
    end

    def resource_record
      find_referenced_record(object.resource_type, object.resource_id)
    end

    # A comment's topic titles its body rather than sitting beside it, so it leads.
    def heading_first(hash)
      headings, rest = hash.partition { |key, _| HEADING_KEYS.include?(key.to_s) }
      headings.sort_by { |key, _| HEADING_KEYS.index(key.to_s) } + rest
    end

    def array_rows(array, label, depth)
      return [ { label: label, value: "(empty)", depth: depth } ] if array.empty?

      if array.all? { |item| named_entity?(item) }
        [ { label: label, value: array.map { |item| entity_label(item) }.join(", "), depth: depth } ]
      elsif array.all? { |item| reference?(item) }
        header = label ? [ { label: label, value: nil, depth: depth } ] : []
        child_depth = label ? depth + 1 : depth
        header + array.flat_map { |item| reference_rows(nil, item, child_depth) }
      elsif array.all? { |item| attachment_change?(item) }
        array.map { |item| attachment_row(label, item, depth) }
      else
        [ { label: label, value: array.map { |item| display_value(item) }.join(", "), depth: depth } ]
      end
    end

    def reference?(item)
      Analytics::EventReferenceLoader.reference?(item)
    end

    # An attachment is staged on the record and has no id until the save lands,
    # so it travels as a filename rather than as a reference to look up.
    def attachment_change?(item)
      item.is_a?(Hash) && item["type"] == "ActiveStorage::Attachment" &&
        item["action"].present? && item["id"].blank? && item["record_id"].blank?
    end

    # A file has no page to link to, so it reads as its name — kept on a removal
    # too, since the blob it named is gone by the time anyone reads this.
    def attachment_row(label, item, depth)
      { label: label, depth: depth, action: item["action"], value: item["filename"].presence }
    end

    def named_entity?(item)
      item.is_a?(Hash) && (item["name"].present? || item["title"].present?)
    end

    def entity_label(item)
      name = item["name"] || item["title"]
      type = item["type"]
      type.present? ? "#{name} (#{type.to_s.underscore.humanize})" : name
    end

    # The link, then what the record actually said — a comment's body reads better
    # than "a comment was added".
    def reference_rows(label, item, depth)
      rows = [ reference_row(label, item, depth) ]
      rows += change_rows(item["changes"], depth + 1)
      rows += flatten_rows(item["attributes"], nil, depth + 1) if item["attributes"].present?
      rows
    end

    # A nested record's diffs read like the record's own: field, then before, then
    # after. The order comes from here rather than the payload — MySQL reorders
    # the keys of a JSON object.
    def change_rows(diffs, depth)
      return [] unless diffs.is_a?(Hash)

      diffs.filter_map do |field, diff|
        diff = {} unless diff.is_a?(Hash)
        next if blank_change?(diff)

        { label: humanize_key(field), depth: depth,
          change: { before: display_value(diff["before"]), after: display_value(diff["after"]) } }
      end
    end

    def blank_change?(diff)
      diff["before"].blank? && diff["after"].blank?
    end

    def reference_row(label, item, depth)
      type = item["type"] || item["record_type"]
      id = item["id"] || item["record_id"]
      record = find_referenced_record(type, id)
      text = safe_label(record) || item["label"].presence || "#{type} ##{id}"
      { label: label, depth: depth, action: item["action"],
        link: { text: text, path: show_path_for(record) } }
    end

    # The form submission a form-driven write was stamped with, linked to its own page.
    def form_submission_row
      type, id = Analytics::EventReferenceLoader.form_submission_pair(properties_hash)
      return unless id

      submission = find_referenced_record(type, id)
      { label: "From form submission", depth: 0,
        link: { text: submission&.title || "Form submission ##{id}", path: show_path_for(submission) } }
    end

    # A model's own title/name can raise on records it wasn't written for, and a
    # change log is not the place to find out.
    def safe_label(record)
      label = record.try(:title).presence || record.try(:name).presence
      label.is_a?(String) ? label : label&.to_s
    rescue StandardError
      nil
    end

    # Prefer the page-level cache (one query per type, built by
    # Analytics::EventReferenceLoader) and only fall back to a direct lookup when
    # no cache was supplied (e.g. specs or the single-event detail page).
    def find_referenced_record(type, id)
      cache = context[:record_cache]
      return cache[[ type.to_s, id ]] if cache

      klass = type.to_s.safe_constantize
      return nil unless klass.respond_to?(:find_by) && klass < ApplicationRecord

      klass.find_by(id: id)
    rescue StandardError
      nil
    end

    def show_path_for(record)
      return nil unless record

      h.polymorphic_path(record)
    rescue StandardError
      nil
    end

    # Friendlier labels for keys whose humanized form is dev-speak. Both
    # result_count (index searches) and the legacy page_result_count (older
    # tagging events, before both unified on result_count) read the same.
    KEY_LABELS = {
      "result_count" => "Results found",
      "page_result_count" => "Results found"
    }.freeze
    private_constant :KEY_LABELS

    def humanize_key(key)
      KEY_LABELS[key.to_s] || key.to_s.humanize
    end

    def display_value(value)
      case value
      when nil, "" then "(empty)"
      when ISO_TIMESTAMP then Time.zone.parse(value)&.strftime("%b %-d, %Y %-l:%M %p") || value
      when true then "Yes"
      when false then "No"
      when Hash, Array then value.to_json
      else value.to_s
      end
    end
  end
end
