class GrantPeriodsController < ApplicationController
  FUNDER_NAME_SQL = "COALESCE(NULLIF(grants.funder_display_name, ''), " \
                    "(SELECT organizations.name FROM organizations WHERE grants.funder_type = 'Organization' AND organizations.id = grants.funder_id), " \
                    "(SELECT CONCAT(people.first_name, ' ', people.last_name) FROM people WHERE grants.funder_type = 'Person' AND people.id = grants.funder_id))".freeze
  SORTS = {
    "period" => "#{GrantPeriod::STARTS_SQL} %{dir}",
    "grant" => "grants.name %{dir}",
    "funder" => "#{FUNDER_NAME_SQL} %{dir}",
    "amount" => "grant_periods.amount_cents %{dir}",
    "awarded" => "#{GrantPeriod::ALLOCATED_CENTS_SUBQUERY} %{dir}",
    "remaining" => "(grant_periods.amount_cents - #{GrantPeriod::ALLOCATED_CENTS_SUBQUERY}) %{dir}",
    "scholarships" => "(SELECT COUNT(*) FROM scholarships WHERE scholarships.grant_period_id = grant_periods.id " \
                      "AND scholarships.agreement_response_status <> 'declined') %{dir}",
    "received" => "grant_periods.funds_received_on %{dir}",
    "deadline" => "grant_periods.funds_allocation_deadline %{dir}"
  }.freeze

  before_action :set_grant_period, only: %i[edit update destroy]

  def index
    authorize!
    @grant = Grant.find_by(id: params[:grant_id]) if params[:grant_id].present?
    @filter_funder = GlobalID::Locator.locate_signed(params[:funder_sgid]) if params[:funder_sgid].present?

    if turbo_frame_request?
      @sort = params[:sort].presence_in(SORTS.keys)
      @sort_direction = params[:direction] == "asc" ? "asc" : "desc"
      scope = filter_grant_periods(authorized_scope(GrantPeriod.all)).joins(:grant).includes(:scholarships, grant: :funder)
      scope = scope.order(Arel.sql(format(SORTS[@sort], dir: @sort_direction))) if @sort
      @grant_periods = scope.latest_first.page(params[:page])
      render :grant_periods_results
    else
      @grant_options = authorized_scope(Grant.all).includes(:funder).by_name
      render :index
    end
  end

  def new
    grant = Grant.find(params[:grant_id]) if params[:grant_id].present?
    @grant_period = grant&.grant_periods&.first&.following || GrantPeriod.new(grant: grant, eligibility_criteria: grant&.eligibility_criteria, tasks: grant&.tasks)
    authorize! @grant_period
    set_grant_options
  end

  def create
    @grant_period = if params[:grant_id].present?
      Grant.find(params[:grant_id]).grant_periods.build(grant_period_params)
    else
      GrantPeriod.new(grant_period_params.merge(grant_id: params.dig(:grant_period, :grant_id)))
    end
    authorize! @grant_period

    if @grant_period.save(context: [ :create, GrantPeriod::FORM_CONTEXT ])
      redirect_to return_path(@grant_period.grant), notice: "Grant period added.", status: :see_other
    else
      set_grant_options
      render :new, status: :unprocessable_content
    end
  end

  def edit
    authorize! @grant_period
  end

  def update
    authorize! @grant_period

    @grant_period.assign_attributes(grant_period_params)
    if @grant_period.save(context: [ :update, GrantPeriod::FORM_CONTEXT ])
      redirect_to return_path(@grant_period.grant), notice: "Grant period updated.", status: :see_other
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    authorize! @grant_period
    grant = @grant_period.grant

    if @grant_period.destroy
      redirect_to return_path(grant), notice: "Grant period removed.", status: :see_other
    else
      redirect_to return_path(grant), alert: "Can't remove a grant period that has scholarships. Remove its scholarships first.", status: :see_other
    end
  end

  private

  # Back to the periods list when the edit was opened from it, else the grant.
  def return_path(grant)
    params[:return_to] == "grant_periods" || grant.nil? ? grant_periods_path(grant_id: grant&.id) : grant_path(grant)
  end
  helper_method :return_path

  def filter_grant_periods(scope)
    scope = scope.where(grant_id: params[:grant_id]) if params[:grant_id].present?
    scope = scope.where(grant_id: Grant.where(funder: @filter_funder).select(:id)) if @filter_funder
    from = parse_date(params[:from])
    to = parse_date(params[:to])
    scope = scope.overlapping(from, to) if from || to

    case params[:funds]
    when "available" then scope.with_funds_remaining
    when "none" then scope.fully_issued
    else scope
    end
  end

  def parse_date(value)
    Date.iso8601(value) if value.present?
  rescue Date::Error
    nil
  end

  # The grant picker on a period added from the list, which has no grant yet.
  def set_grant_options
    return if params[:grant_id].present?

    @grant_options = authorized_scope(Grant.all).includes(:funder).by_name
  end

  def set_grant_period
    @grant_period = GrantPeriod.find(params[:id])
  end

  def grant_period_params
    params.require(:grant_period).permit(
      *GrantPeriod::FORM_ATTRIBUTES.without(:id), :eligibility_criteria, :tasks,
      comments_attributes: [ :id, :topic, :body, :flagged, :_destroy ],
      notifications_attributes: Notification::PERMITTED_LOG_ATTRIBUTES
    )
  end
end
