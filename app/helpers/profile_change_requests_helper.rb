module ProfileChangeRequestsHelper
  CHANGE_REQUEST_RETURN_TO = "change_request".freeze

  # The params an edit page opened from a request's card carries so it can send the admin back to that card.
  def change_request_return_params(request)
    { return_to: CHANGE_REQUEST_RETURN_TO, change_request_id: request.id }
  end

  def returning_to_change_request?
    params[:return_to] == CHANGE_REQUEST_RETURN_TO && params[:change_request_id].present?
  end

  # Back to the request's card in the queue, highlighted, with Mark as done as its main button.
  def change_request_return_path
    request = ProfileChangeRequest.find_by(id: params[:change_request_id])
    return profile_change_requests_path unless request

    profile_change_requests_path(status: request.status, highlight: request.id, edited: 1, anchor: dom_id(request))
  end

  def change_request_return_fields
    return unless returning_to_change_request?

    safe_join([ hidden_field_tag(:return_to, CHANGE_REQUEST_RETURN_TO), hidden_field_tag(:change_request_id, params[:change_request_id]) ])
  end

  # The queue with its current person/organization/status/submitter/type filters, overriding any given.
  def change_requests_queue_path(status: @status, submitted_by: @submitted_by, type: @type, person: @person, organization: @organization)
    profile_change_requests_path(status: status, person_id: person&.id, organization_id: organization&.id, submitted_by: submitted_by, type: type)
  end

  def person_change_requests_path(person)
    filtered_change_requests_path(person.profile_change_requests, person_id: person.id)
  end

  def organization_change_requests_path(organization)
    filtered_change_requests_path(ProfileChangeRequest.about_organization(organization), organization_id: organization.id)
  end

  # The queue filtered to these requests, opened on the tab that has something to
  # show: pending when any are waiting, otherwise the latest request's status.
  def filtered_change_requests_path(requests, **filters)
    status = requests.newest_first.pick(:status) unless requests.pending.exists?
    profile_change_requests_path(**filters, status: status || "pending")
  end

  # [path, label] for the change-request queue's eyebrow. A "From change request"
  # link in a change log (Ahoy::EventDecorator#return_to_params) names the log it
  # came from and the row it sat on, so the eyebrow returns there rather than to a
  # generic default: "record" is a record's inline log (back to that record),
  # "activities" is the admin activities index (back to it, filtered to the record).
  def change_requests_return_link(person, organization = nil)
    link = case params[:return_to]
    when "activities" then activities_return_link
    when "record" then record_return_link
    end
    return link if link
    return [ edit_person_path(person), person.full_name ] if person
    return [ edit_organization_path(organization), organization.name ] if organization

    [ root_path, "Home" ]
  end

  private

  # The change log row that linked in. Its resource is the record the row was
  # about — the inline log's own record, and the index's resource filter.
  def returning_activity
    @returning_activity ||= Ahoy::Event.find_by(id: params[:return_activity])
  end

  def activities_return_link
    event = returning_activity
    [ admin_activities_events_path(resource_type: event&.resource_type.presence,
                                   resource_id: event&.resource_id.presence), "Activity log" ]
  end

  # nil when the row names no record we can look up and label, so the caller falls
  # back to the person/home default.
  def record_return_link
    record = returning_record
    path = record && record_return_path(record)
    label = Analytics::EventBuilder.safe_title(record).to_s.presence if path

    [ path, label ] if label
  end

  def returning_record
    event = returning_activity
    klass = event&.resource_type.to_s.safe_constantize
    return nil unless klass.respond_to?(:find_by) && klass < ApplicationRecord

    klass.find_by(id: event.resource_id)
  end

  # The page the record's own change log is on: its edit screen, falling back to
  # its show page for a record with no edit route.
  def record_return_path(record)
    edit_polymorphic_path(record)
  rescue StandardError
    record_show_path(record)
  end

  def record_show_path(record)
    polymorphic_path(record)
  rescue StandardError
    nil
  end
end
