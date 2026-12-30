class ProfessionalLicensesController < ApplicationController
  VALID_SORTS = %w[kind number].freeze

  def index
    authorize!
    scope = ProfessionalLicense.search_by_params(params, with_requests: allowed_to?(:search?, ProfileChangeRequest))
      .includes(:person, :continuing_education_registrations)
    @sort = VALID_SORTS.include?(params[:sort]) ? params[:sort] : nil
    @sort_direction = params[:direction] == "asc" ? "asc" : "desc"
    scope = @sort ? scope.order(@sort.to_sym => @sort_direction) : scope.order(created_at: :desc)
    @professional_licenses = scope.paginate(page: params[:page], per_page: 25)
    render :professional_licenses_results if turbo_frame_request?
  end

  def new
    @professional_license = ProfessionalLicense.new(person_id: params[:person_id])
    authorize! @professional_license
  end

  def create
    @professional_license = ProfessionalLicense.new(professional_license_params)
    authorize! @professional_license

    if @professional_license.save
      redirect_to professional_licenses_path, notice: "License added for #{@professional_license.person.full_name}."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    @professional_license = ProfessionalLicense
      .includes(continuing_education_registrations: { event_registration: [ :event, :registrant ] })
      .find(params[:id])
    authorize! @professional_license
  end

  def update
    @professional_license = ProfessionalLicense.find(params[:id])
    authorize! @professional_license

    if @professional_license.update(license_edit_params)
      redirect_to helpers.professional_license_return_path(@professional_license), notice: "License updated for #{@professional_license.person.full_name}."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  private

  def professional_license_params
    params.require(:professional_license).permit(:person_id, :number, :kind, :issuing_state, :issuing_state_outside_usa, :issuing_country, :expires_on)
  end

  # The registrant is fixed once a license exists — edits change the license
  # fields only, never who it belongs to.
  def license_edit_params
    params.require(:professional_license).permit(:number, :kind, :issuing_state, :issuing_state_outside_usa, :issuing_country, :expires_on)
  end
end
