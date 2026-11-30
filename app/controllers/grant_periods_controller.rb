class GrantPeriodsController < ApplicationController
  before_action :set_grant_period, only: %i[edit update destroy]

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
      redirect_to grant_path(@grant_period.grant), notice: "Grant period updated.", status: :see_other
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    authorize! @grant_period
    grant = @grant_period.grant

    if @grant_period.destroy
      redirect_to grant_path(grant), notice: "Grant period removed.", status: :see_other
    else
      redirect_to grant_path(grant), alert: "Can't remove a grant period that has scholarships. Remove its scholarships first.", status: :see_other
    end
  end

  private

  def set_grant_period
    @grant_period = GrantPeriod.find(params[:id])
  end

  def grant_period_params
    params.require(:grant_period).permit(*GrantPeriod::FORM_ATTRIBUTES.without(:id), :eligibility_criteria, :tasks)
  end
end
