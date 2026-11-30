require "csv"

class EventRegistrationImportsController < ApplicationController
  SCHOLARSHIP_GRANTS_NEEDED = "Pick a grant with room for every scholarship below, then import.".freeze

  # Admin-only flow for bulk-importing registrants into one event from a CSV.
  #
  #   new      → pick the event + upload form
  #   template → download the header row to fill in
  #   create   → dry-run preview of what would be created (nothing written)
  #   confirm → run the real import against the stashed file, with the grant
  #             picked per scholarship; back to the preview while one is missing
  #
  # The uploaded file is stashed as an ActiveStorage blob between the preview and
  # confirm steps (too large for the cookie session), and purged once the import
  # runs. The chosen event id travels through the preview's hidden fields so
  # confirm can reopen the blob.

  def new
    authorize! EventRegistration, to: :import?
    @events = importable_events
    @event = Event.find_by(id: params[:event_id])
  end

  def create
    authorize! EventRegistration, to: :import?
    @events = importable_events
    @event = Event.find_by(id: params[:event_id])
    return render_new_error("Choose an event to import into.") if @event.nil?
    return render_new_error(missing_form_message) unless EventRegistrationImporter.importable?(@event)

    file = params[:file]
    return render_new_error("Choose a CSV file to import.") if file.blank?
    return render_new_error("That file must be a .csv.") unless supported?(file)

    @filename = file.original_filename
    begin
      @blob = ActiveStorage::Blob.create_and_upload!(io: file.open, filename: @filename)
      @result = run_import(file.path, dry_run: true)
    rescue => e
      @blob&.purge
      return render_new_error("Could not read that file: #{e.message}")
    end
    render_preview
  end

  def confirm
    authorize! EventRegistration, to: :import?
    @event = Event.find(params[:event_id])
    @blob = ActiveStorage::Blob.find_signed!(params[:signed_id])
    @filename = @blob.filename.to_s
    result = @blob.open do |tempfile|
      @result = run_import(tempfile.path, dry_run: true)
      run_import(tempfile.path, dry_run: false) if @result.scholarships_fundable?
    end
    return render_preview(alert: "Nothing was imported yet. #{SCHOLARSHIP_GRANTS_NEEDED}") unless result

    @blob.purge
    redirect_to registrants_event_path(@event), notice: import_notice(result)
  rescue ActiveSupport::MessageVerifier::InvalidSignature, ActiveRecord::RecordNotFound
    redirect_to new_event_registration_import_path,
                alert: "That upload is no longer available — please choose the file again."
  rescue EventRegistrationImporter::ScholarshipFundingError => e
    render_preview(alert: "Nothing was imported. #{e.message}")
  end

  def template
    authorize! EventRegistration, to: :import?

    csv = CSV.generate { |out| out << EventRegistrationImporter::Columns::TEMPLATE_HEADERS }
    send_data csv, filename: "event-registrants-import-template.csv",
                   type: "text/csv", disposition: "attachment"
  end

  private

  def render_preview(alert: nil)
    flash.now[:alert] = alert if alert
    @grant_options = Grant.select("grants.*, #{Grant::ALLOCATED_CENTS_SUBQUERY} AS allocated_cents").order(:name).map do |grant|
      [ "#{grant.name} (#{helpers.dollars_from_cents(grant.amount_cents - grant.allocated_cents.to_i)} left)", grant.id ]
    end
    # Rendering (not redirecting) on a POST: Turbo only displays non-redirect form
    # responses when the status is 4xx/5xx, so the preview needs 422.
    render :create, status: :unprocessable_content
  end

  # Back to admin home when the importer was opened from there, else the event's registrants.
  def import_back_link
    return [ "Admin home", admin_path ] if params[:return_to] == "admin_home"
    return [ "Registrants", registrants_event_path(@event) ] if @event

    [ "Events", events_path ]
  end
  helper_method :import_back_link

  def run_import(path, dry_run:, source: @filename)
    EventRegistrationImporter.call(
      file_path: path, event: @event, grants: picked_grants,
      import_user: current_user, source: source, dry_run: dry_run
    )
  end

  # Row number → the Grant picked for its scholarship, or nil for Unfunded. A row
  # left on "Pick a grant…" stays out, so the importer still asks for it.
  def picked_grants
    picks = params.permit(scholarship_grants: {})[:scholarship_grants].to_h.compact_blank
    grants = Grant.where(id: picks.values).index_by { |grant| grant.id.to_s }
    picks.each_with_object({}) do |(number, choice), map|
      next map[number.to_i] = nil if choice == EventRegistrationImporter::UNFUNDED

      map[number.to_i] = grants[choice] if grants[choice]
    end
  end

  def importable_events
    Event.order(start_date: :desc)
  end

  def supported?(file)
    extension_for(file).in?(EventRegistrationImporter::SUPPORTED_EXTENSIONS)
  end

  def extension_for(file)
    File.extname(file.original_filename.to_s).delete(".").downcase
  end

  def render_new_error(message)
    flash.now[:alert] = message
    render :new, status: :unprocessable_content
  end

  def missing_form_message
    "“#{@event.title}” has no registration form with an organization field, so imported " \
      "registrants couldn't be reconciled. Add one to the event first."
  end

  def import_notice(result)
    "Import complete — #{result.registrations_created} registrations created " \
      "(#{result.people_created} new people, #{result.people_matched} matched)" \
      "#{", #{result.registrations_kept} kept the portal's status" if result.registrations_kept.positive?}" \
      "#{", #{result.registrations_updated} status updates" if result.registrations_updated.positive?}" \
      "#{", #{result.organizations_to_reconcile} orgs to reconcile" if result.organizations_to_reconcile.positive?}" \
      "#{", #{result.scholarships_recorded} scholarships (#{helpers.dollars_from_cents(result.scholarships_amount_cents)})" if result.scholarships_recorded.positive?}" \
      "#{", #{result.payments_recorded} payments (#{helpers.dollars_from_cents(result.payments_amount_cents)})" if result.payments_recorded.positive?}" \
      "#{", #{result.discounts_recorded} discounts (#{helpers.dollars_from_cents(result.discounts_amount_cents)})" if result.discounts_recorded.positive?}" \
      "#{", #{result.ce_enrollments} CE enrollments" if result.ce_enrollments.positive?}" \
      "#{", #{result.skipped.size} rows skipped" if result.skipped.any?}" \
      "#{untranslated_notice(result.untranslated_addresses)}."
  end

  def untranslated_notice(untranslated)
    return if untranslated.empty?

    outcomes = untranslated.keys.map { |field| field == :country ? "country left blank" : "state kept" }
    ", #{helpers.pluralize(untranslated.values.sum { |values| values.values.sum }, 'address value')} " \
      "the dropdowns don't offer (#{outcomes.join(', ')})"
  end
end
