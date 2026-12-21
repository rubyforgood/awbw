class FeaturesController < ApplicationController
  ADMIN_CREATORS = "admins".freeze

  before_action :set_feature, only: %i[ show edit update destroy ]

  def index
    authorize! Feature
    scope = authorized_scope(Feature.all)

    if turbo_frame_request?
      @total = scope.count
      @features = filtered_features(scope).decorate
      @sorted_by_logged = sorted_by_logged?
      render :features_results
    else
      present_areas = scope.distinct.pluck(:area)
      present_statuses = scope.distinct.pluck(:display_status)
      @areas = Feature::AREAS.select { |area| present_areas.include?(area[:key]) }
      @statuses = Feature::DISPLAY_STATUSES.slice(*present_statuses)
      @creators = User.where(id: scope.select(:created_by_id)).includes(:person).sort_by { |user| user.full_name.downcase }
    end
  end

  def show
    authorize! @feature
    @feature = @feature.decorate
  end

  def new
    @feature = Feature.new(display_status: Feature::ADMIN_ONLY_STATUS, released_on: Date.current)
    authorize! @feature
  end

  def edit
    authorize! @feature
  end

  def create
    @feature = Feature.new(feature_params)
    authorize! @feature

    if @feature.save
      redirect_to @feature, notice: "Feature was successfully created."
    else
      render :new, status: :unprocessable_content
    end
  end

  def update
    authorize! @feature

    if @feature.update(feature_params)
      redirect_to @feature, notice: "Feature was successfully updated.", status: :see_other
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    authorize! @feature
    @feature.destroy!
    redirect_to features_path, notice: "Feature was successfully deleted.", status: :see_other
  end

  def import
    authorize! Feature, to: :create?
    result = FeatureCatalog.new.import!

    notice = if result.any?
      parts = []
      parts << "added #{result.created}" if result.created.positive?
      parts << "filled in #{result.updated}" if result.updated.positive?
      "Latest updates synced — #{parts.join(', ')} #{'feature'.pluralize(result.total)}."
    else
      "You're all caught up — no new updates."
    end
    notice += " Kept #{result.skipped} edited in-app #{'feature'.pluralize(result.skipped)} as-is." if result.skipped.positive?
    redirect_to features_path, notice: notice
  end

  private

  def filtered_features(scope)
    scope = scope.where(area: params[:area]) if params[:area].present?
    scope = scope.where(display_status: params[:display_status]) if params[:display_status].present?
    scope = filter_by_creator(scope, params[:created_by]) if params[:created_by].present?

    if params[:query].present?
      q = "%#{Feature.sanitize_sql_like(params[:query].strip)}%"
      scope = scope.where("features.name LIKE :q OR features.summary LIKE :q OR features.pro_tips LIKE :q", q: q)
    end

    released_from = PlausibleDate.parse(params[:released_from])
    released_to = PlausibleDate.parse(params[:released_to])
    scope = scope.where(released_on: released_from..) if released_from
    scope = scope.where(released_on: ..released_to) if released_to

    scope = scope.order(feature_order)
    return scope if params[:direction] == "asc" || sorted_by_logged?

    scope.matches_first(:name, params[:query])
  end

  def filter_by_creator(scope, created_by)
    return scope.created_by_admins if created_by == ADMIN_CREATORS

    scope.where(created_by_id: created_by)
  end

  # A chosen "date logged" sort leads; release date then breaks ties.
  def feature_order
    by_release = { released_on: params[:direction] == "asc" ? :asc : :desc, name: :asc }
    return by_release unless sorted_by_logged?

    { created_at: params[:logged_direction].to_sym, **by_release }
  end

  def sorted_by_logged?
    %w[asc desc].include?(params[:logged_direction])
  end

  def set_feature
    @feature = Feature.find(params[:id])
  end

  def feature_params
    params.require(:feature).permit(
      :name, :area, :display_status, :summary, :pro_tips,
      :external_url, :action_path, :pr_number, :released_on, :published, :rhino_description
    )
  end
end
