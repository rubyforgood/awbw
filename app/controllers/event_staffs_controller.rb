class EventStaffsController < ApplicationController
  before_action :set_event_staff, only: %i[ edit update destroy ]
  VALID_SORTS = %w[person event title expected_to_attend created_at].freeze

  def index
    authorize!
    return render :index unless turbo_frame_request?

    base_scope = EventStaff.includes(:person, :event)
    filtered = sorted(base_scope.search_by_params(params, with_requests: allowed_to?(:search?, ProfileChangeRequest)))
    @count_display = count_display(filtered.count, base_scope.count)
    @event_staffs = filtered.paginate(page: params[:page], per_page: params[:number_of_items_per_page].presence || 25)
    render :event_staffs_results
  end

  def new
    @event_staff = EventStaff.new(event_id: params[:event_id], person_id: params[:person_id], title: "Staff")
    authorize! @event_staff
  end

  def create
    @event_staff = EventStaff.new(event_staff_params)
    authorize! @event_staff

    if @event_staff.save
      redirect_to event_staffs_path, notice: "#{@event_staff.person.full_name} added as staff on #{@event_staff.event.title}.", status: :see_other
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
    authorize! @event_staff
  end

  def update
    authorize! @event_staff

    if @event_staff.update(event_staff_update_params)
      redirect_to event_staffs_path, notice: "Updated #{@event_staff.person.full_name} on #{@event_staff.event.title}.", status: :see_other
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    authorize! @event_staff
    @event_staff.destroy!
    redirect_to event_staffs_path, notice: "Removed #{@event_staff.person.full_name} from #{@event_staff.event.title}'s staff.", status: :see_other
  end

  private

  def set_event_staff
    @event_staff = EventStaff.includes(:person, :event).find(params[:id])
  end

  def sorted(scope)
    @sort = VALID_SORTS.include?(params[:sort]) ? params[:sort] : "created_at"
    @sort_direction = params[:direction] == "asc" ? "asc" : "desc"
    case @sort
    when "person"
      scope.joins(:person).reorder(Arel.sql("people.first_name #{@sort_direction}, people.last_name #{@sort_direction}"))
    when "event"
      scope.joins(:event).reorder(Arel.sql("events.start_date #{@sort_direction}, events.title #{@sort_direction}"))
    when "title"
      scope.reorder(title: @sort_direction)
    when "expected_to_attend"
      scope.reorder(expected_to_attend: @sort_direction, created_at: :desc)
    else
      scope.reorder(created_at: @sort_direction)
    end
  end

  def event_staff_params
    params.require(:event_staff).permit(:event_id, :person_id, :title, :expected_to_attend, :bio)
  end

  def event_staff_update_params
    params.require(:event_staff).permit(:title, :expected_to_attend, :bio)
  end
end
