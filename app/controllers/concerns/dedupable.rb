# frozen_string_literal: true

module Dedupable
  extend ActiveSupport::Concern
  include NotDuplicateMarking

  included do
    helper_method :dedupe_return, :dedupe_list_path, :dedupe_carried_params
  end

  CandidateGroup = Struct.new(:label, :records, :reasons, :tier, keyword_init: true)

  # The fallback for models with no candidate finder: records sharing a name.
  def self.name_groups(model_class)
    groups = model_class.all
      .group_by { |record| record.name.to_s.strip.downcase }
      .select { |_name, records| records.size > 1 }
      .map { |name, records| CandidateGroup.new(label: name, records: records, reasons: []) }
    NotDuplicateFilter.new(model_class).call(groups)
  end

  # belongs_to links not shown as a field: listed read-only on the preview, and the merge
  # fills the keeper's empty ones from the duplicate.
  def self.linked_associations(model_class, shown_columns)
    model_class.reflect_on_all_associations(:belongs_to).select do |assoc|
      fk = assoc.foreign_key.to_s
      model_class.column_names.include?(fk) && shown_columns.exclude?(fk)
    end
  end

  # Who created/updated a record and when: listed read-only, never edited or filled onto the keeper.
  AUDIT_COLUMNS = %w[created_by_id updated_by_id created_at updated_at].freeze

  # :fills when the keeper's link is empty, :dropped when the keeper has its own,
  # nil when there's nothing to lose.
  def self.link_outcome(assoc, keep, delete)
    linked = delete.public_send(assoc.name)
    return if linked.nil? || linked == keep.public_send(assoc.name)
    return :dropped if keep.public_send(assoc.name) || linked == keep

    :fills
  end

  def self.fill_empty_links(keep, delete, associations)
    associations.each do |assoc|
      keep.public_send("#{assoc.name}=", delete.public_send(assoc.name)) if link_outcome(assoc, keep, delete) == :fills
    end
  end

  MERGED_STAMP_NOTE = "Saved during a merge"

  # Who created and last edited the deleted record, and when, written onto the keeper's
  # change log at their original times so they outlive the merge. Its own Ahoy events
  # already move to the keeper (ModelDeduper), so a stamp one of those covers is skipped —
  # what's left is history older than Ahoy. Named apart from create/update so creation
  # counts and the created_by backfill never read them as the keeper's own. Ahoy's tracker
  # clamps an event to its visit's start, so these are written directly — and without the
  # visit-required validation, since a merge with no tracked visit still keeps them.
  def self.log_merged_stamps(keep, delete, visit:, label:)
    properties = { resource_type: keep.class.name, resource_id: keep.id,
                   resource_title: Analytics::EventBuilder.safe_title(keep),
                   note: MERGED_STAMP_NOTE, merged_from: "#{label} (##{delete.id})" }
    merged_stamps(delete).each do |action, time, user_id|
      Ahoy::Event.new(visit: visit, user_id: user_id, time: time, properties: properties,
                      resource_type: keep.class.name, resource_id: keep.id,
                      name: "#{action}.#{keep.class.table_name.singularize}").save!(validate: false)
    end
  end

  # [ action, time, user_id ] for each stamp of the deleted record its own events don't cover.
  def self.merged_stamps(delete)
    events = Ahoy::Event.where(resource_type: delete.class.name, resource_id: delete.id)
    singular = delete.class.table_name.singularize
    created_at = delete.try(:created_at)
    updated_at = delete.try(:updated_at)

    stamps = []
    if created_at && !events.exists?(name: "create.#{singular}")
      stamps << [ "created_before_merge", created_at, delete.try(:created_by_id) ]
    end
    # Never edited after creation: the created stamp already says it.
    edited = updated_at && !(created_at && updated_at - created_at < 1.minute)
    if edited && !events.where(name: "update.#{singular}", time: (updated_at - 1.minute)..).exists?
      stamps << [ "edited_before_merge", updated_at, delete.try(:updated_by_id) ]
    end
    stamps
  end

  # Copies the deleted record's value into each listed column the keeper left blank.
  def self.fill_blank_columns(keep, delete, columns)
    columns.each do |name|
      keep[name] = delete[name] if keep[name].blank? && delete[name].present?
    end
  end

  def dedupe_index
    config = dedupe_config
    mc = config[:model_class]
    authorize! mc, to: :dedupe?

    load_candidate_groups(config)
    load_marked_pairs
    @dedupe = build_dedupe_vars(config)
    @just_merged = dedupe_just_merged(config)

    render "dedupes/index"
  end

  def dedupe_preview
    config = dedupe_config
    mc = config[:model_class]
    authorize! mc, to: :dedupe?
    mn = mc.model_name.singular

    if params["#{mn}_to_delete_id"].blank? || params["#{mn}_to_keep_id"].blank?
      return redirect_to dedupe_list_path
    end
    if params["#{mn}_to_delete_id"] == params["#{mn}_to_keep_id"]
      return redirect_to dedupe_list_path,
        alert: "You must select two different #{mc.model_name.human.pluralize.downcase} to dedupe."
    end

    @record_to_delete = mc.find_by(id: params["#{mn}_to_delete_id"])
    @record_to_keep = mc.find_by(id: params["#{mn}_to_keep_id"])
    unless @record_to_delete && @record_to_keep
      missing = [ @record_to_delete ? nil : params["#{mn}_to_delete_id"],
                  @record_to_keep ? nil : params["#{mn}_to_keep_id"] ].compact
      return redirect_to dedupe_list_path,
        alert: "#{mc.model_name.human} not found (ID: #{missing.join(', ')})."
    end
    deduper = ModelDeduper.new(model_class: mc, movable_attachments: config[:movable_attachments],
                               reference_columns: config[:reference_columns])
    @reassignment_delete = deduper.reassignment_preview(@record_to_delete)
    @reassignment_keep = deduper.reassignment_preview(@record_to_keep)
    @history_delete = deduper.history_preview(@record_to_delete)
    @history_keep = deduper.history_preview(@record_to_keep)
    @lost_references = deduper.lost_references(@record_to_delete)
    @attachment_plan = deduper.attachment_plan(@record_to_keep, @record_to_delete)
    @unhandled_references = deduper.unhandled_references(@record_to_delete)
    @merge_notes = Array(config[:merge_notes]&.call(@record_to_keep, @record_to_delete))
    @merge_outcomes = config[:merge_outcomes]&.call(@record_to_keep, @record_to_delete) || {}
    @merge_blocks = Array(config[:merge_blocks]&.call(@record_to_keep, @record_to_delete))
    @dedupe = build_dedupe_vars(config)
    @choice_options = config[:choice_options]&.call(@record_to_keep, @record_to_delete) || {}
    hidden = Array(config[:hidden_columns]&.call(@record_to_keep, @record_to_delete))
    @dedupe[:editable_columns] -= hidden if hidden.any? && @dedupe[:editable_columns]

    render "dedupes/preview"
  end

  def dedupe_update_keep
    config = dedupe_config
    mc = config[:model_class]
    authorize! mc, to: :dedupe?
    mn = mc.model_name.singular

    record = mc.find(params[:id])
    keep_param_key = "#{mn}_to_keep"

    record.update!(params.require(keep_param_key).permit(dedupe_editable_columns(config, record))) if params[keep_param_key].present?

    head :ok
  rescue ActionPolicy::Unauthorized
    raise
  rescue StandardError => e
    render json: { error: e.message }, status: :unprocessable_content
  end

  def dedupe_perform
    config = dedupe_config
    mc = config[:model_class]
    authorize! mc, to: :dedupe?
    mn = mc.model_name.singular

    record_to_delete = mc.find(params["#{mn}_to_delete_id"])
    record_to_keep = mc.find(params["#{mn}_to_keep_id"])

    unhandled = ModelDeduper.new(model_class: mc, reference_columns: config[:reference_columns])
                            .unhandled_references(record_to_delete)
    if unhandled.any?
      tables = unhandled.map { |ref| ref[:table] }.uniq.join(", ")
      return redirect_to dedupe_list_path,
        alert: "Can't merge: #{tables} still reference this #{mc.model_name.human.downcase} and the deduper doesn't reassign them. A developer needs to teach ModelDeduper about them before merging."
    end

    blocks = Array(config[:merge_blocks]&.call(record_to_keep, record_to_delete))
    if blocks.any?
      return redirect_to dedupe_list_path, alert: "Can't merge: #{blocks.join(' ')}"
    end

    keep_param_key = "#{mn}_to_keep"
    if params[keep_param_key].present?
      record_to_keep.assign_attributes(params.require(keep_param_key).permit(dedupe_editable_columns(config, record_to_keep)))
    end

    Dedupable.fill_empty_links(record_to_keep, record_to_delete, dedupe_linked_associations(config))
    Dedupable.fill_blank_columns(record_to_keep, record_to_delete, Array(config[:fill_blank_columns]).map(&:to_s))

    # Combine values that must survive the merge rather than be replaced wholesale
    # (e.g. an org's FileMaker codes), so the kept record keeps both records' links.
    config[:merge_keeper]&.call(record_to_keep, record_to_delete)

    deduper = ModelDeduper.new(model_class: mc, logger: Rails.logger, dry_run: false, min_usage: 0,
                               movable_attachments: config[:movable_attachments],
                               reference_columns: config[:reference_columns])

    if respond_to?(:track_event, true)
      track_event("dedupe.#{mn}", {
        resource_type: mc.name,
        resource_id: record_to_keep.id,
        deleted_record: dedupe_parameter_filter.filter(record_to_delete.attributes),
        kept_record: { id: record_to_keep.id, name: dedupe_record_label(config, record_to_keep) },
        associations_moved: deduper.reassignment_counts(record_to_delete).values.sum,
        **config[:event_details]&.call(record_to_keep, record_to_delete).to_h
      })
    end

    # Merge (which deletes the duplicate) before saving the keeper's edits, so a
    # uniqueness validation scoped to name+email (people) doesn't see the record
    # being deleted as a conflict. Atomic: a failed save rolls the merge back.
    ActiveRecord::Base.transaction do
      Dedupable.log_merged_stamps(record_to_keep, record_to_delete, visit: try(:ahoy)&.visit,
                                  label: dedupe_merged_label(config, record_to_delete))
      deduper.merge(record_to_keep, record_to_delete)
      # After the duplicate's records have moved onto the keeper, reconcile any that
      # need it (e.g. re-crediting a moved scholarship to the keeper's registrant).
      # Runs inside the transaction so a failure rolls the whole merge back.
      config[:after_merge]&.call(record_to_keep)
      record_to_keep.save! if record_to_keep.changed?
    end

    # The toast fades in seconds; this keeps the outcome on the index until the next merge.
    flash[:dedupe_merged] = { "deleted_label" => dedupe_merged_label(config, record_to_delete).to_s,
                              "kept_id" => record_to_keep.id }
    label = mc.model_name.human.pluralize
    redirect_to dedupe_return&.dig(:path) || dedupe_list_path,
      notice: "#{label} merged successfully. '#{dedupe_merged_label(config, record_to_delete)}' was merged into '#{dedupe_merged_label(config, record_to_keep)}'."
  rescue ActionPolicy::Unauthorized
    raise
  rescue StandardError => e
    redirect_to dedupe_list_path,
      alert: "Error merging: #{e.message}"
  end

  private

  def not_duplicate_model = dedupe_config[:model_class]

  # Swaps the card for whatever's left of its group, so an admin working down a long list keeps their spot and open sections.
  def respond_to_dismissal(group_ids, notice)
    respond_to do |format|
      format.html { super }
      format.turbo_stream do
        config = dedupe_config
        flash.now[:notice] = notice
        load_candidate_groups(config)
        @group_ids = group_ids
        @remaining_groups = @possible_duplicate_groups.select { |group| group.records.all? { |record| group_ids.include?(record.id) } }
        @dedupe = build_dedupe_vars(config)
        load_marked_pairs
        render "dedupes/dismiss"
      end
    end
  end

  # The dedupe index, still narrowed to the match type it was filtered by.
  def dedupe_list_path = url_for(action: :dedupe_index, match: params[:match].presence, only_path: true)

  def dedupe_carried_params = { match: params[:match].presence, **dedupe_return&.dig(:params).to_h }.compact

  # Where a merge started from outside the dedupe index returns to, with the params that carry it.
  def dedupe_return
    person_id = params[:person_id].presence
    return unless person_id

    carry = { return_to: params[:return_to], person_id: person_id }
    case params[:return_to]
    when "person_show" then { label: "Back to profile", path: person_path(person_id), params: carry }
    when "person_edit" then { label: "Back to edit person", path: edit_person_path(person_id), params: carry }
    end
  end

  # The merge that just redirected here: the deleted record's label and the surviving
  # record (nil once it's gone), linked to its page when the model has one.
  def dedupe_just_merged(config)
    merged = flash[:dedupe_merged]
    return unless merged.is_a?(Hash)

    kept = config[:model_class].find_by(id: merged["kept_id"])
    path_helper = "#{config[:model_class].model_name.singular_route_key}_path"
    { deleted_label: merged["deleted_label"],
      kept_label: kept && dedupe_merged_label(config, kept),
      kept_path: kept && respond_to?(path_helper, true) ? public_send(path_helper, kept) : nil }
  end

  def dedupe_linked_associations(config)
    shown = dedupe_editable_columns(config) + Array(config[:read_only_columns]).map(&:to_s) + dedupe_audit_columns(config)
    Dedupable.linked_associations(config[:model_class], shown)
  end

  # The preview only renders editable_columns when a config lists them, so only those are accepted.
  def dedupe_editable_columns(config, record = nil)
    columns = config[:editable_columns].presence || (config[:model_class].column_names - %w[id legacy_id] - AUDIT_COLUMNS)
    record ? columns - Hash(config[:locked_columns]&.call(record)).keys : columns
  end

  def dedupe_audit_columns(config)
    config.fetch(:audit_columns) { AUDIT_COLUMNS.select { |name| config[:model_class].column_names.include?(name) } }.map(&:to_s)
  end

  def dedupe_record_label(config, record)
    (config[:record_label] || :name.to_proc).call(record)
  end

  def dedupe_merged_label(config, record)
    config[:merged_label] ? config[:merged_label].call(record) : dedupe_record_label(config, record)
  end

  # Keeps credentials (a login's password hash and tokens) out of the tracked deleted record.
  def dedupe_parameter_filter
    ActiveSupport::ParameterFilter.new(%i[passw crypt salt token secret otp])
  end

  # Subclasses must implement this, returning a hash with:
  #   model_class:        The ActiveRecord model (e.g. Category)
  #   domain:             Symbol for DomainTheme (e.g. :categories) (optional, derived from model)
  #   belongs_to_options: Hash or Proc of { column_name => collection } for select fields (optional)
  #   remote_select_options: Hash of { belongs_to column_name => search model } rendering an
  #                       ajax-search TomSelect picker on the keeper instead of a fixed dropdown —
  #                       for a target set too large to enumerate (e.g. author_id => "person") (optional)
  #   field_notes:        Hash of { column_name => hint } rendered under the keeper's field, to guide
  #                       an admin on what to enter (e.g. full_name is a legacy free-text author) (optional)
  #   column_sections:    Hash of { column_name => heading } starting a titled group of field rows at
  #                       that column, e.g. a person's profile settings (optional)
  #   field_logins:       Lambda(record) returning { column_name => User } for fields holding a login's
  #                       email, so the preview flags them with the login's status (optional)
  #   locked_columns:     Lambda(keep) returning { column_name => reason } for editable columns shown
  #                       read-only on this keeper and never accepted on save (optional)
  #   deprecated_columns: Array of column names to render muted with a "Deprecated" badge (optional)
  #   editable_columns:   Array of column names the preview shows and lets an admin edit on the keeper;
  #                       only these are accepted on save (optional, defaults to every column)
  #   fill_blank_columns: Array of editable column names the merge fills from the deleted record when
  #                       the keeper's is blank (e.g. member_since) (optional)
  #   hidden_columns:     Lambda(keep, delete) returning editable_columns this pair's preview leaves out,
  #                       e.g. attendance days past the event's length (optional)
  #   column_labels:      Hash of { column_name => label } for read-only rows (optional)
  #   field_links:        Hash of { column_name => Lambda(record) returning a URL } linking a shown
  #                       value, e.g. a registration's ticket (optional)
  #   choice_options:     Lambda(keep, delete) returning { column_name => [ [ label, value ], … ] } — the
  #                       keeper picks from a list, applied only when the merge runs (no autosave), for a
  #                       unique value the duplicate holds until it's deleted, e.g. a ticket slug (optional)
  #   read_only_columns:  Array of column names shown side by side for comparison but not editable —
  #                       e.g. a login's email and sign-in history (optional)
  #   audit_columns:      Columns listed read-only at the bottom of Links & history and never filled onto
  #                       the keeper (optional, defaults to whichever AUDIT_COLUMNS the model has)
  #   record_label:       Lambda(record) naming a record across the deduper when #name doesn't tell two
  #                       apart, e.g. two logins of one person (optional, defaults to #name)
  #   merged_label:       Lambda(record) naming a record in the "just merged" banner and flash, when two
  #                       same-named records need more to tell them apart (optional, defaults to record_label)
  #   search_model:       Search model the index pickers query (optional, defaults to the model's own
  #                       remote search), e.g. "user_any_status" to reach logins that can't sign in.
  #                       The pickers also match a portal id or FileMaker code (SearchController#dedupe_results)
  #   search_hint:        Placeholder naming what the pickers match (optional, defaults to name or title, plus
  #                       email / FileMaker code when the search covers them, plus portal ID)
  #   reference_columns:  Array of column names that reference this model in any table but carry no DB
  #                       foreign key, so the merge moves them too (e.g. created_by_id stamps) (optional)
  #   movable_attachments: Array of has_one_attached names to move to the keeper when it has none
  #                       (otherwise dropped with the deleted record), e.g. %w[thumbnail header] (optional)
  #   preview_images:     Lambda(record) returning that record's attached images (ActiveStorage
  #                       attachments) so the preview shows them side by side for comparison (optional)
  #   merge_notes:        Lambda(keep, delete) returning an array of informational (non-blocking)
  #                       strings to surface on the preview (e.g. "both people have a login") (optional)
  #   merge_outcomes:     Lambda(keep, delete) returning { fields: { column_name => { keep:, delete: } },
  #                       records: { record => text } } — what the merge changes beyond keeping the keeper's
  #                       values, flagged beside that field or moving record; a text may be
  #                       { text:, loss: true } to flag a value the merge loses; pending_emails:
  #                       { login => outcome_chip kind } flags a shown login's pending email change (optional)
  #   merge_blocks:       Lambda(keep, delete) returning an array of reasons this particular merge is
  #                       unsafe (e.g. both people already have memberships). Any reason disables
  #                       the preview's merge button and refuses the POST (optional)
  #   match_filters:      Hash of { match key => label } offered as filters on the index; needs a
  #                       candidate_finder whose groups respond to #matches (those keys) (optional)
  #   record_extras:      Lambda(record) returning extra detail string for index listing (optional)
  #   record_partial:     Partial rendering a record's whole line on the index (local: record), in place
  #                       of record_label + record_extras — e.g. to link it or add a hover card (optional)
  #   back_path:          Override the index eyebrow's return path (e.g. when the deduper was
  #                       opened from an event's registrants page, not the model index) (optional)
  #   back_label:         Label for that eyebrow link, without the "← " prefix (optional)
  #   subtitle:           Extra line under the index header, e.g. naming the scope being deduped (optional)
  #   event_details:      Lambda(keep, delete) returning extra properties for the merge's Ahoy event, e.g.
  #                       the logins a people merge folds away, so one event holds the undo data (optional)
  #   after_merge:        Lambda(keep) run inside the merge transaction AFTER the duplicate's records
  #                       have moved onto the keeper — to reconcile anything the move leaves inconsistent
  #                       (e.g. re-credit a moved scholarship to the keeper's registrant). Raise to roll back (optional)
  def dedupe_config
    raise NotImplementedError, "#{self.class} must implement #dedupe_config"
  end

  # Candidate duplicate groups for the index. A config may supply a
  # :candidate_finder (a callable returning objects that respond to #label,
  # #records, and #reasons — e.g. OrganizationServices::DuplicateFinder); without
  # one, fall back to exact normalized-name grouping. Finders leave out pairs marked "Not duplicates".
  def dedupe_candidate_groups(config)
    finder = config[:candidate_finder]
    return Array(finder.call) if finder

    Dedupable.name_groups(config[:model_class])
  end

  def load_candidate_groups(config)
    groups = dedupe_candidate_groups(config)
    filters = config[:match_filters].to_h
    @match_filter = params[:match].presence_in(filters.keys)
    @possible_duplicate_groups = @match_filter ? groups.select { |group| group.matches.include?(@match_filter) } : groups
    return if filters.empty? || groups.empty?

    counts = groups.flat_map(&:matches).tally
    @match_options = [ [ nil, "All", groups.size ] ] + filters.filter_map do |key, label|
      [ key, label, counts.fetch(key, 0) ] if counts.key?(key) || key == @match_filter
    end
  end

  def dedupe_search_hint(model_class)
    terms = [ model_class.remote_search_columns.include?("title") ? "title" : "name" ]
    terms << "email" if model_class.remote_search_columns.any? { |column| column.include?("email") }
    terms << "FileMaker code" if model_class.respond_to?(:with_filemaker_code)
    "Search by #{(terms << "portal ID").to_sentence(two_words_connector: " or ", last_word_connector: ", or ")}"
  end

  def build_dedupe_vars(config)
    mc = config[:model_class]
    mn = mc.model_name.singular
    opts = config[:belongs_to_options]

    {
      domain: config[:domain] || mc.model_name.plural.to_sym,
      model_label: mc.model_name.human,
      model_label_plural: mc.model_name.human.pluralize,
      model_name: mn,
      delete_id_param: "#{mn}_to_delete_id",
      keep_id_param: "#{mn}_to_keep_id",
      keep_param_key: "#{mn}_to_keep".to_sym,
      search_model: "#{config[:search_model] || mn}#{SearchController::DEDUPE_SUFFIX}",
      search_hint: config[:search_hint] || dedupe_search_hint(mc),
      editable_columns: config[:editable_columns],
      read_only_columns: Array(config[:read_only_columns]).map(&:to_s),
      column_labels: config[:column_labels] || {},
      field_links: config[:field_links] || {},
      audit_columns: dedupe_audit_columns(config),
      linked_associations: dedupe_linked_associations(config),
      record_label: config[:record_label] || :name.to_proc,
      union_columns: Array(config[:union_columns]).map(&:to_s),
      fill_blank_columns: Array(config[:fill_blank_columns]).map(&:to_s),
      belongs_to_options: opts.is_a?(Proc) ? opts.call : (opts || {}),
      remote_select_options: config[:remote_select_options] || {},
      field_notes: config[:field_notes] || {},
      column_sections: config[:column_sections] || {},
      field_logins: config[:field_logins],
      locked_columns: config[:locked_columns],
      deprecated_columns: Array(config[:deprecated_columns]).map(&:to_s),
      preview_images: config[:preview_images],
      record_extras: config[:record_extras],
      record_partial: config[:record_partial],
      back_path: config[:back_path],
      back_label: config[:back_label],
      subtitle: config[:subtitle]
    }
  end
end
