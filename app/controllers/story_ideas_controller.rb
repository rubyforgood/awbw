class StoryIdeasController < ApplicationController
  SORTABLE_COLUMNS = %w[author name windows_type workshop organization updated_at created_at promoted].freeze

  include TagAssignable, StoryIdeaFormVariables
  before_action :set_story_idea, only: [ :show, :edit, :update, :destroy ]

  def index
    authorize!
    per_page = params[:number_of_items_per_page].presence || 25
    base_scope = authorized_scope(StoryIdea.with_author_credit
                                           .includes(:windows_type, :organization, :updated_by, story_idea_workshops: :workshop))
    filtered = base_scope.search_by_params(params)
    @sort = SORTABLE_COLUMNS.include?(params[:sort]) ? params[:sort] : "created_at"
    @sort_direction = params[:direction] == "asc" ? "asc" : "desc"
    sorted = apply_sort(filtered, @sort, @sort_direction)
    sorted = sorted.matches_first(:title, params[:query]) if params[:sort].blank?
    @story_ideas = sorted.paginate(page: params[:page], per_page: per_page).decorate
    @story_ideas_count = filtered.count == base_scope.count ? base_scope.count : "#{filtered.count}/#{base_scope.count}"
    @organizations = authorized_scope(Organization.all, as: :affiliated).order(:name)
  end

  def show
    authorize! @story_idea
  end

  def new
    @story_idea = StoryIdea.new
    authorize! @story_idea

    set_story_idea_form_variables
  end

  def edit
    authorize! @story_idea

    set_story_idea_form_variables
  end

  def create
    @story_idea = StoryIdea.new(story_idea_params.except(:category_ids, :sector_ids))
    # Credit the submitter as the author, so the idea lists on their profile by
    # authorship like every other content type. An admin can reassign it later.
    @story_idea.author ||= current_user.person
    @story_idea.organization_required = !allowed_to?(:omit_organization?, StoryIdea)
    authorize! @story_idea

    success = false

    StoryIdea.transaction do
      if @story_idea.save
        assign_associations(@story_idea)
        NotificationServices::NotifyAuthors.call(record: @story_idea, kind: :idea_submitted)
        NotificationServices::CreateNotification.call(
          noticeable: @story_idea,
          kind: :idea_submitted_fyi,
          recipient_role: :admin,
          recipient_email: Setting.programs_email,
          notification_type: 0)
        success = true
      end
    rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotSaved, ActiveRecord::RecordNotUnique => e
      Rails.logger.error "StoryIdea create failed: #{e.class} - #{e.message}"
      raise ActiveRecord::Rollback
    end

    if success
      if params[:return_to] == "story_share"
        redirect_to story_shares_path,
                    notice: "Thank you for sharing your story! Our team will review it soon."
      elsif allowed_to?(:show?, @story_idea)
        redirect_to @story_idea, notice: "StoryIdea was successfully created."
      else
        redirect_to root_path, notice: "StoryIdea was successfully created."
      end
    else
      set_story_idea_form_variables
      render :new, status: :unprocessable_content
    end
  end

  def update
    authorize! @story_idea

    success = false

    StoryIdea.transaction do
      @story_idea.assign_attributes(story_idea_params.except(:images, :category_ids, :sector_ids))
      @story_idea.organization_required = !allowed_to?(:omit_organization?, StoryIdea)
      if @story_idea.save
        assign_associations(@story_idea)
        success = true
      end
    rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotSaved, ActiveRecord::RecordNotUnique => e
      Rails.logger.error "StoryIdea update failed: #{e.class} - #{e.message}"
      raise ActiveRecord::Rollback
    end

    if success
      flash[:notice] = "StoryIdea was successfully updated."
      if allowed_to?(:show?, @story_idea)
        redirect_to @story_idea, status: :see_other
      else
        redirect_to root_path, status: :see_other
      end
    else
      set_story_idea_form_variables
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    authorize! @story_idea

    @story_idea.destroy!
    redirect_to story_ideas_path, notice: "StoryIdea was successfully destroyed."
  end

  private

  def apply_sort(scope, column, direction)
    dir = direction.to_sym
    sql_dir = dir == :asc ? "ASC" : "DESC"
    case column
    when "author"
      scope.order_by_author(direction)
    when "name"
      scope.reorder(id: dir)
    when "windows_type"
      scope.left_joins(:windows_type).reorder(WindowsType.arel_table[:short_name].public_send(dir))
    when "workshop"
      # Sorts on the same text the column displays: a link's typed-in title wins over its workshop's.
      workshop_title = <<~SQL.squish
        (SELECT MIN(COALESCE(NULLIF(siw.external_workshop_title, ''), w.title))
         FROM story_ideas_workshops siw
         LEFT JOIN workshops w ON w.id = siw.workshop_id
         WHERE siw.story_idea_id = story_ideas.id)
      SQL
      scope.reorder(Arel.sql("#{workshop_title} #{sql_dir}"))
    when "organization"
      scope.left_joins(:organization).reorder(Organization.arel_table[:name].public_send(dir))
    when "promoted"
      scope.reorder(Arel.sql("EXISTS (SELECT 1 FROM stories WHERE stories.story_idea_id = story_ideas.id) #{sql_dir}"))
    else
      scope.reorder(column => dir)
    end
  end

  def set_story_idea
    @story_idea = StoryIdea.find(params[:id])
  end

  def story_idea_params
    params.require(:story_idea).permit(
      :title, :rhino_body, :youtube_url,
      :permission_given, :funder_only, :author_credit_preference,
      :author_id, :co_author_id, :co_author_credit_preference, :spotlighted_facilitator_id,
      :windows_type_id, :organization_id,
      :created_by_id, :updated_by_id,
      category_ids: [],
      sector_ids: [],
      story_idea_workshops_attributes: [ :id, :workshop_id, :external_workshop_title, :position, :_destroy ],
      primary_asset_attributes: [ :id, :file, :_destroy ],
      gallery_assets_attributes: [ :id, :file, :_destroy ],
      comments_attributes: [ :id, :topic, :body, :flagged, :_destroy ],
      notifications_attributes: Notification::PERMITTED_LOG_ATTRIBUTES
    )
  end
end
