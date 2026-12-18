class WorkshopIdeasController < ApplicationController
  SORTABLE_COLUMNS = %w[title timeframe author windows_type organization updated_at created_at promoted].freeze

  include TagAssignable
  before_action :set_workshop_idea, only: [ :show, :edit, :update, :destroy ]

  def index
    authorize!
    per_page = params[:number_of_items_per_page].presence || 25
    base_scope = authorized_scope(WorkshopIdea.with_author_credit.includes(:workshops, :organization, :windows_type))
    filtered = base_scope.search(params.slice(:title, :author_name))
    filtered = filtered.credited_to_person(Person.find_by(id: params[:credited_person_id])) if params[:credited_person_id].present?
    # Ideas carry an organization directly or credit through the org's active facilitators.
    if params[:organization_id].present?
      organization = Organization.find_by(id: params[:organization_id])
      filtered = organization ? filtered.where(id: organization.affiliated_workshop_ideas.select(:id)) : filtered.none
    end
    @sort = SORTABLE_COLUMNS.include?(params[:sort]) ? params[:sort] : "created_at"
    @sort_direction = params[:direction] == "asc" ? "asc" : "desc"
    @workshop_ideas = apply_sort(filtered, @sort, @sort_direction).paginate(page: params[:page], per_page: per_page).decorate
    total = base_scope.count
    matching = filtered.count
    @workshop_ideas_count = matching == total ? total : "#{matching}/#{total}"
    @organizations = authorized_scope(Organization.all, as: :affiliated).order(:name)
  end

  def show
    authorize! @workshop_idea
    @workshop_idea = @workshop_idea.decorate
  end

  def new
    @workshop_idea = WorkshopIdea.new
    authorize! @workshop_idea
    set_form_variables
  end

  def create
    @workshop_idea = WorkshopIdea.new(workshop_idea_params)
    # Credit the submitting account's person as the author, so the idea lists on
    # their profile by authorship like every other content type.
    @workshop_idea.author ||= current_user.person
    authorize! @workshop_idea

    if save_with_tags
      NotificationServices::NotifyAuthors.call(record: @workshop_idea, kind: :idea_submitted)
      NotificationServices::CreateNotification.call(
        noticeable: @workshop_idea,
        kind: :idea_submitted_fyi,
        recipient_role: :admin,
        recipient_email: Setting.programs_email,
        notification_type: 0)

      flash[:notice] = "Workshop idea was successfully created."
      if allowed_to?(:show?, @workshop_idea)
        redirect_to @workshop_idea
      else
        redirect_to root_path
      end
    else
      set_form_variables
      render :new, status: :unprocessable_content
    end
  end

  def edit
    authorize! @workshop_idea
    set_form_variables
  end

  def update
    authorize! @workshop_idea
    @workshop_idea.assign_attributes(workshop_idea_params)

    if save_with_tags
      redirect_to @workshop_idea, notice: "Workshop idea was successfully updated.", status: :see_other
    else
      set_form_variables
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    authorize! @workshop_idea
    if @workshop_idea.destroy
      redirect_to workshop_ideas_path, notice: "Workshop idea was successfully destroyed.", status: :see_other
    else
      redirect_to edit_workshop_idea_path(@workshop_idea), alert: @workshop_idea.errors.full_messages.to_sentence, status: :see_other
    end
  end

  private

  def save_with_tags
    WorkshopIdea.transaction do
      saved = @workshop_idea.save
      # The form for a promoted idea has no tag fields, so its tags stay as they are.
      assign_associations(@workshop_idea) if saved && params[:workshop_idea].key?(:category_ids)
      saved
    end
  rescue ActiveRecord::RecordNotUnique => e
    Rails.logger.error "WorkshopIdea save failed: #{e.class} - #{e.message}"
    @workshop_idea.errors.add(:base, "could not be saved due to a conflict. Please try again.")
    false
  end

  def apply_sort(scope, column, direction)
    dir = direction.to_sym
    sql_dir = dir == :asc ? "ASC" : "DESC"
    case column
    when "author"
      scope.order_by_author(direction)
    when "timeframe"
      ideas = WorkshopIdea.arel_table
      total_minutes = WorkshopIdea::TIME_COLUMNS.map { |time| ideas.coalesce(ideas[time], Arel::Nodes.build_quoted(0)) }.reduce(:+)
      scope.reorder(total_minutes.public_send(dir))
    when "windows_type"
      scope.left_joins(:windows_type).reorder(WindowsType.arel_table[:short_name].public_send(dir))
    when "organization"
      scope.left_joins(:organization).reorder(Organization.arel_table[:name].public_send(dir))
    when "promoted"
      scope.reorder(Arel.sql("EXISTS (SELECT 1 FROM workshops WHERE workshops.workshop_idea_id = workshop_ideas.id) #{sql_dir}"))
    else
      scope.reorder(column => dir)
    end
  end

  def set_form_variables
    @sectors = Sector.published.order(:name)
    @selected_sector_ids = submitted_tag_ids(:workshop_idea, :sector_ids) || @workshop_idea.sector_ids
    @selected_category_ids = submitted_tag_ids(:workshop_idea, :category_ids) || @workshop_idea.category_ids
    @windows_types = WindowsType.all
    @organizations = authorized_scope(Organization.all, as: :currently_affiliated).order(:name).includes(:windows_type)
    @categories_grouped = workshop_categories_grouped
    @workshop_idea.build_primary_asset if @workshop_idea.primary_asset.blank?
    @workshop_idea.gallery_assets.build
  end

  # Submitters pick who the workshop is for; staff add the rest of the tags when reviewing.
  def workshop_categories_grouped
    grouped = Category
      .includes(:category_type)
      .published
      .order(:position, :name)
      .group_by(&:category_type)
      .select { |type, _| type&.published? && !type.story_specific? && !type.profile_specific? }
      .sort_by { |type, _| [ type.name == AgeGroupTaggable::AGE_RANGE_CATEGORY_TYPE ? 0 : 1, type.name.downcase ] }
    return grouped if allowed_to?(:edit?, @workshop_idea)

    grouped.select { |type, _| type.name == AgeGroupTaggable::AGE_RANGE_CATEGORY_TYPE }
  end

  def set_workshop_idea
    @workshop_idea = WorkshopIdea.find(params[:id])
  end

  # Strong parameters
  def workshop_idea_params
    params.require(:workshop_idea).permit(
      :title, :staff_notes, :author_id, :author_credit_preference, :permission_given,
      :windows_type_id, :organization_id,
      :time_closing, :time_creation, :time_demonstration,
      :time_hours, :time_intro, :time_minutes,
      :time_opening, :time_opening_circle, :time_warm_up,

      :closing, :closing_spanish,
      :creation, :creation_spanish,
      :demonstration, :demonstration_spanish,
      :description, :description_spanish,
      :instructions, :instructions_spanish,
      :introduction, :introduction_spanish,
      :materials, :materials_spanish,
      :notes, :notes_spanish,
      :objective, :objective_spanish,
      :opening_circle, :opening_circle_spanish,
      :optional_materials, :optional_materials_spanish,
      :setup, :setup_spanish,
      :tips, :tips_spanish,
      :timeframe, :timeframe_spanish,
      :visualization, :visualization_spanish,
      :warm_up, :warm_up_spanish,

      :rhino_objective,
      :rhino_materials,
      :rhino_optional_materials,
      :rhino_setup,
      :rhino_introduction,
      :rhino_opening_circle,
      :rhino_demonstration,
      :rhino_warm_up,
      :rhino_visualization,
      :rhino_creation,
      :rhino_closing,
      :rhino_notes,
      :rhino_tips,
      :rhino_misc1,
      :rhino_misc2,
      :rhino_extra_field,

      :rhino_objective_spanish,
      :rhino_materials_spanish,
      :rhino_optional_materials_spanish,
      :rhino_setup_spanish,
      :rhino_introduction_spanish,
      :rhino_opening_circle_spanish,
      :rhino_demonstration_spanish,
      :rhino_warm_up_spanish,
      :rhino_visualization_spanish,
      :rhino_creation_spanish,
      :rhino_closing_spanish,
      :rhino_notes_spanish,
      :rhino_tips_spanish,
      :rhino_misc1_spanish,
      :rhino_misc2_spanish,
      :rhino_extra_field_spanish,

      primary_asset_attributes: [ :id, :file, :_destroy ],
      gallery_assets_attributes: [ :id, :file, :_destroy ],

      comments_attributes: [ :id, :topic, :body, :flagged, :_destroy ],
      notifications_attributes: Notification::PERMITTED_LOG_ATTRIBUTES
    )
  end
end
