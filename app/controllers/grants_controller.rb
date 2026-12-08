class GrantsController < ApplicationController
  PERIOD_AMOUNT_SQL = "(SELECT COALESCE(SUM(grant_periods.amount_cents), 0) FROM grant_periods WHERE grant_periods.grant_id = grants.id)".freeze
  ALLOCATED_SQL = "(SELECT COALESCE(SUM(scholarships.amount_cents), 0) FROM scholarships " \
                  "JOIN grant_periods ON grant_periods.id = scholarships.grant_period_id " \
                  "WHERE grant_periods.grant_id = grants.id AND scholarships.agreement_response_status <> 'declined')".freeze
  # The deadline the row shows: the latest period with funds left, else the latest period.
  CURRENT_DEADLINE_SQL = "(SELECT grant_periods.funds_allocation_deadline FROM grant_periods WHERE grant_periods.grant_id = grants.id " \
                         "ORDER BY grant_periods.amount_cents > #{GrantPeriod::ALLOCATED_CENTS_SUBQUERY} DESC, " \
                         "#{GrantPeriod::STARTS_SQL} DESC, grant_periods.id DESC LIMIT 1)".freeze
  SORTS = {
    "name" => "grants.name %{dir}",
    "funder" => "#{Grant::FUNDER_NAME_SQL} %{dir}",
    "periods" => "(SELECT COUNT(*) FROM grant_periods WHERE grant_periods.grant_id = grants.id) %{dir}",
    "amount" => "#{PERIOD_AMOUNT_SQL} %{dir}",
    "remaining" => "(#{PERIOD_AMOUNT_SQL} - #{ALLOCATED_SQL}) %{dir}",
    "allocated" => "#{ALLOCATED_SQL} %{dir}",
    "scholarships" => "(SELECT COUNT(*) FROM scholarships JOIN grant_periods ON grant_periods.id = scholarships.grant_period_id " \
                      "WHERE grant_periods.grant_id = grants.id AND scholarships.agreement_response_status <> 'declined') %{dir}",
    "deadline" => "#{CURRENT_DEADLINE_SQL} %{dir}"
  }.freeze

  include AhoyTracking
  before_action :set_grant, only: [ :show, :edit, :update, :destroy ]

  def index
    authorize!

    # Scoped to a single funder when linked from a person/org edit page. Resolve
    # the funder from a matching grant (avoids reflection on the type param) so the
    # header banner can name it; filter_grants scopes the rows to the same funder.
    if params[:funder_id].present? && Grant::FUNDER_TYPES.include?(params[:funder_type])
      @funder = authorized_scope(Grant.all)
                 .where(funder_id: params[:funder_id], funder_type: params[:funder_type])
                 .first&.funder
    end

    # The full page renders only the header, filters, and an empty results frame;
    # the frame's src request (turbo_frame_request?) loads the filtered rows.
    if turbo_frame_request?
      @sort = params[:sort].presence_in(SORTS.keys)
      @sort_direction = params[:direction] == "asc" ? "asc" : "desc"
      scope = filter_grants(authorized_scope(Grant.all)).includes(:funder, grant_periods: { scholarships: { allocation: :allocatable } })
      scope = scope.order(Arel.sql(format(SORTS[@sort], dir: @sort_direction))) if @sort
      @grants = scope.funds_remaining_first.order(:id)
                     .paginate(page: params[:page], per_page: params[:number_of_items_per_page].presence || 50)
      track_index_intent(Grant, @grants, params)
      render :grants_results
    else
      render :index
    end
  end

  def show
    authorize! @grant
    ActiveRecord::Associations::Preloader.new(records: [ @grant ], associations: { grant_periods: { scholarships: :recipient } }).call
    track_view(@grant)
  end

  def new
    @grant = Grant.new
    authorize! @grant
    set_form_variables
  end

  def edit
    authorize! @grant
    set_scholarships
    set_form_variables
  end

  def create
    @grant = Grant.new(grant_params)
    authorize! @grant

    if !hold_for_year_in_name? && @grant.save(context: [ :create, GrantPeriod::FORM_CONTEXT ])
      redirect_to @grant, notice: "Grant was successfully created."
    else
      set_form_variables
      render :new, status: :unprocessable_content
    end
  end

  def update
    authorize! @grant

    # Periods are edited on their own pages; only a new grant takes its first one inline.
    @grant.assign_attributes(grant_params.except(:grant_periods_attributes))
    if !hold_for_year_in_name? && @grant.save
      redirect_to @grant, notice: "Grant was successfully updated.", status: :see_other
    else
      set_scholarships
      set_form_variables
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    authorize! @grant

    if @grant.destroy
      redirect_to grants_path, notice: "Grant was successfully destroyed."
    else
      redirect_to @grant, alert: "Can't delete a grant that has associated scholarships. Remove its scholarships first.", status: :see_other
    end
  end

  private

  # A year typed into the name stops the save once; the re-rendered form asks to confirm it.
  def hold_for_year_in_name?
    return false if !@grant.year_in_name? || params[:year_in_name_confirmed].present?

    @grant.errors.add(:name, "has a year in it, but each grant period shows its own year. Leave it out, or save again to keep it.")
    true
  end

  # Narrow the index by the optional filter inputs. Each filter is a no-op when
  # its param is blank or unrecognized, so combinations stack cleanly.
  def filter_grants(scope)
    scope = scope.where("grants.name LIKE ?", "%#{Grant.sanitize_sql_like(params[:name])}%") if params[:name].present?
    scope = filter_by_funder_name(scope, params[:funder_name]) if params[:funder_name].present?

    scope = case params[:funds]
    when "available" then scope.with_funds_remaining
    when "none" then scope.fully_issued
    else scope
    end

    scope = scope.where(funder_type: params[:funder_type]) if Grant::FUNDER_TYPES.include?(params[:funder_type])
    scope = scope.where(funder_id: params[:funder_id]) if params[:funder_id].present?

    scope = case params[:planned_giving]
    when "yes" then scope.where(planned_giving: true)
    when "no" then scope.where(planned_giving: false)
    else scope
    end

    # Sector/category filters back the "View all grants" deep link from the
    # taggings browse page (see TaggingsHelper#tagged_index_path).
    scope = scope.sector_names_all(params[:sector_names_all]) if params[:sector_names_all].present?
    scope = scope.category_names_all(params[:category_names_all]) if params[:category_names_all].present?

    case params[:tasks]
    when "completed" then scope.all_tasks_completed
    when "outstanding" then scope.tasks_outstanding
    else scope
    end
  end

  # Match grants whose polymorphic funder (Organization or Person) name contains
  # the query. Resolve matching funder ids per type, then OR the two sides so the
  # other active filters on `scope` apply to both.
  def filter_by_funder_name(scope, query)
    like = "%#{Grant.sanitize_sql_like(query)}%"
    org_ids = Organization.where("name LIKE ?", like).pluck(:id)
    person_ids = Person.where("first_name LIKE :q OR legal_first_name LIKE :q OR last_name LIKE :q OR CONCAT(first_name, ' ', last_name) LIKE :q OR CONCAT(legal_first_name, ' ', last_name) LIKE :q", q: like).pluck(:id)
    scope.where(funder_type: "Organization", funder_id: org_ids)
         .or(scope.where(funder_type: "Person", funder_id: person_ids))
  end

  def set_grant
    @grant = Grant.find(params[:id])
  end

  def set_scholarships
    @scholarships = @grant.scholarships
                          .includes(:recipient, :grant_period)
                          .order(created_at: :desc)
                          .paginate(page: params[:page], per_page: 10)
  end

  # Sector chips, grouped category checkboxes, and the image upload fields on the
  # grant form.
  def set_form_variables
    @sectors = Sector.published.order(:name)
    @categories_grouped =
      Category
        .includes(:category_type)
        .published
        .order(:position, :name)
        .group_by(&:category_type)
        .select { |type, _| type.nil? || (type.published? && !type.story_specific? && !type.profile_specific?) }
        .sort_by { |type, _| type&.name.to_s.downcase }

    @grant.build_primary_asset if @grant.primary_asset.blank?
    @grant.gallery_assets.build
  end

  def grant_params
    params.require(:grant).permit(
      :name, :description, :funder_sgid, :funder_display_name, :eligibility_criteria, :tasks,
      :planned_giving, :in_memoriam,
      grant_periods_attributes: GrantPeriod::FORM_ATTRIBUTES,
      sector_ids: [], category_ids: [],
      primary_asset_attributes: [ :id, :file, :_destroy ],
      gallery_assets_attributes: [ :id, :file, :_destroy ],
      comments_attributes: [ :id, :topic, :body, :flagged, :_destroy ],
      notifications_attributes: Notification::PERMITTED_LOG_ATTRIBUTES
    )
  end
end
