class GrantPeriodsController < ApplicationController
  before_action :set_grant_period, only: %i[edit update destroy]

  def index
    authorize!
    @grant = Grant.find_by(id: params[:grant_id]) if params[:grant_id].present?

    if turbo_frame_request?
      @grant_periods = filter_grant_periods(authorized_scope(GrantPeriod.all))
                         .includes(:scholarships, grant: :funder)
                         .latest_first
                         .page(params[:page])
      render :grant_periods_results
    else
      @grant_options = authorized_scope(Grant.all).includes(:funder).by_name
      render :index
    end
  end

  def new
    grant = Grant.find(params[:grant_id])
    @grant_period = grant.grant_periods.first&.following || GrantPeriod.new(grant: grant, eligibility_criteria: grant.eligibility_criteria, tasks: grant.tasks)
    authorize! @grant_period
  end

  def create
    @grant_period = Grant.find(params[:grant_id]).grant_periods.build(grant_period_params)
    authorize! @grant_period

    if @grant_period.save
      redirect_to grant_path(@grant_period.grant), notice: "Grant period added.", status: :see_other
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
    authorize! @grant_period
  end

  def update
    authorize! @grant_period

    if @grant_period.update(grant_period_params)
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
    params[:return_to] == "grant_periods" ? grant_periods_path(grant_id: grant.id) : grant_path(grant)
  end
  helper_method :return_path

  def filter_grant_periods(scope)
    scope = scope.where(grant_id: params[:grant_id]) if params[:grant_id].present?

    case params[:funds]
    when "available" then scope.with_funds_remaining
    when "none" then scope.fully_issued
    else scope
    end
  end

  def set_grant_period
    @grant_period = GrantPeriod.find(params[:id])
  end

  def grant_period_params
    params.require(:grant_period).permit(*GrantPeriod::FORM_ATTRIBUTES.without(:id), :eligibility_criteria, :tasks)
  end
end
