class StoriesController < ApplicationController
  include ExternallyRedirectable, AhoyTracking, TagAssignable

  skip_before_action :authenticate_user!, only: [ :index, :show ]
  before_action :set_story, only: [ :show, :edit, :update, :destroy ]

  def index
    authorize!
    @author = Person.find_by(id: params[:author_id]) if params[:author_id].present?
    if params[:author_or_organization_sgid].present? && allowed_to?(:index?, Person)
      @author_or_organization = GlobalID::Locator.locate_signed(params[:author_or_organization_sgid], only: [ Person, Organization ])
    end
    if turbo_frame_request?
      per_page = params[:number_of_items_per_page].presence || 12
      base_scope = authorized_scope(Story.with_author_credit
                                         .includes(:windows_type, :organization,
                                                   { story_workshops: :workshop },
                                                   { sectorable_items: :sector },
                                                   { categorizable_items: { category: :category_type } },
                                                   :bookmarks, :primary_asset,
                                                   :story_idea, created_by: :person))
      filtered = base_scope.search_by_params(params)
      filtered = by_author_or_organization(filtered) if @author_or_organization
      sortable = %w[title updated_at created_at tags workshop author organization]
      @sort = sortable.include?(params[:sort]) ? params[:sort] : "created_at"
      @sort_direction = params[:direction] == "asc" ? "asc" : "desc"
      filtered = apply_sort(filtered, @sort, @sort_direction)
      filtered = filtered.matches_first(:title, params[:query]) if params[:sort].blank?
      @stories = filtered.paginate(page: params[:page], per_page: per_page).decorate
      @count_display = count_display(filtered.count, base_scope.count)

      render :stories_results
    else
      @organizations = authorized_scope(Organization.all, as: :affiliated).order(:name) unless allowed_to?(:index?, Person)
      sectors = allowed_to?(:index?, Sector) ? Sector.all : Sector.published
      @sector_options = sectors.excluding_other.order(:name).map do |sector|
        [ sector.name, sector.id, sector.published? ? {} : { data: { admin_only: true } } ]
      end
      render :index
    end
  end

  def show
    @story = @story.decorate
    authorize! @story
    track_view(@story)

    if @story.external_link? && params[:no_redirect].blank?
      redirect_to_external @story.link_target
      nil
    end
  end

  def new
    if params[:story_idea_id].present?
      @story_idea = StoryIdea.find(params[:story_idea_id])
      @story = Story.new(set_story_attributes_from(@story_idea))
    else
      @story = Story.new
    end
    authorize! @story
    if params[:workshop_id].present? && @story.story_workshops.empty?
      @story.story_workshops.build(workshop_id: params[:workshop_id])
    end
    @story.decorate
    set_form_variables
  end

  def edit
    @story = @story.decorate
    authorize! @story
    set_form_variables
    if turbo_frame_request?
      render :editor_lazy
    else
      render :edit
    end
  end

  def create
    @story = Story.new(story_params.except(:category_ids, :sector_ids))
    @story.author ||= @story.story_idea&.author_person
    authorize! @story

    success = false

    Story.transaction do
      if @story.save
        just_published = @story.saved_change_to_published?(to: true)
        assign_associations(@story)
        if params[:promote_idea_assets] == "true"
          @story.attach_assets_from_idea!
        elsif params.dig(:library_asset, :new_assets).present?
          update_asset_owner(@story)
        end
        notify_story_published if just_published
        success = true
      end
    rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotSaved, ActiveRecord::RecordNotUnique => e
      Rails.logger.error "Story create failed: #{e.class} - #{e.message}"
      raise ActiveRecord::Rollback
    end

    if success
      redirect_to story_path(@story, no_redirect: true),
                  notice: "Story was successfully created.", status: :see_other
    else
      @story = @story.decorate
      set_form_variables
      render :new, status: :unprocessable_content
    end
  end

  def update
    authorize! @story
    success = false

    Story.transaction do
      @story.assign_attributes(story_params.except(:images, :category_ids, :sector_ids))
      if @story.save
        just_published = @story.saved_change_to_published?(to: true)
        assign_associations(@story)
        if params[:promote_idea_assets] == "true"
          @story.attach_assets_from_idea!
        end
        notify_story_published if just_published
        success = true
      end
    rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotSaved, ActiveRecord::RecordNotUnique => e
      Rails.logger.error "Story update failed: #{e.class} - #{e.message}"
      raise ActiveRecord::Rollback
    end

    if success
      redirect_to story_path(@story, no_redirect: true),
                  notice: "Story was successfully updated.", status: :see_other
    else
      @story = @story.decorate
      set_form_variables
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    authorize! @story
    @story.destroy!
    redirect_to stories_path, notice: "Story was successfully destroyed."
  end

  # Optional hooks for setting variables for forms or index
  def set_form_variables
    @story_idea = StoryIdea.find(params[:story_idea_id]) if params[:story_idea_id].present?
    @user = User.find(params[:user_id]) if params[:user_id].present?
    @organizations = authorized_scope(Organization.all, as: :affiliated).order(:name)
    @story_ideas = authorized_scope(StoryIdea.includes(:created_by))
                            .references(:users)
                            .order(:created_at)
    @windows_types = WindowsType.all
    @categories_grouped =
      Category
        .includes(:category_type)
        .published
        .order(:position, :name)
        .group_by(&:category_type)
        .select { |type, _| type.nil? || type.published? }
        .reject { |type, _| type&.name.in?(CategoriesTaggable::AUDIENCE_CATEGORY_TYPES) }
        .sort_by { |type, _| [ type&.story_specific? ? 0 : 1, type&.name.to_s.downcase ] }
    @story_audience_label = CategoryType.find_by(name: CategoriesTaggable::STORY_POPULATION_CATEGORY_TYPE)&.display_label
    @story_audience_rows = Category.story_audience_rows
    @sectors = Sector.published.order(:name)
    submitted_sector_ids = Array(params.dig(:story, :sector_ids)).reject(&:blank?)
    submitted_category_ids = Array(params.dig(:story, :category_ids)).reject(&:blank?)
    if submitted_sector_ids.any? || submitted_category_ids.any?
      @preselected_sector_ids = submitted_sector_ids.map(&:to_i)
      @preselected_category_ids = submitted_category_ids.map(&:to_i)
      @preselected_primary_sector_id = params.dig(:story, :primary_sector_id).presence&.to_i
      @preselected_primary_category_id = params.dig(:story, :primary_category_id).presence&.to_i
    elsif @story_idea
      @preselected_sector_ids = @story_idea.sector_ids
      @preselected_category_ids = @story_idea.category_ids
      @preselected_primary_sector_id = @story_idea.primary_sector&.id
      @preselected_primary_category_id = @story_idea.primary_category&.id
    end
    @story.story_workshops.build if @story.story_workshops.blank?
    @story.build_primary_asset if @story.primary_asset.blank?
    @story.gallery_assets.build
  end

  private

  def by_author_or_organization(stories)
    return stories.where(organization: @author_or_organization) if @author_or_organization.is_a?(Organization)

    authorized_scope(stories, as: :by_author, scope_options: { person: @author_or_organization })
  end

  def notify_story_published
    return if @story.notifications.exists?(kind: %w[story_promoted story_shared_with_funder story_promoted_fyi])

    NotificationServices::NotifyAuthors.call(record: @story, kind: @story.funder_only? ? :story_shared_with_funder : :story_promoted)
    notify_story_promoted_fyi
  end

  def notify_story_promoted_fyi
    NotificationServices::CreateNotification.call(
      noticeable: @story,
      kind: :story_promoted_fyi,
      recipient_role: :admin,
      recipient_email: Setting.programs_email,
      notification_type: 0)
  end

  def set_story
    # Accepts both the bare id ("23") and the slugged param ("23-my-great-story");
    # ActiveRecord casts the leading id via `to_i`, so both resolve the same story.
    @story = Story.find(params[:id])
  end

  def apply_sort(scope, column, direction)
    dir = direction.to_sym
    case column
    when "title", "updated_at", "created_at"
      scope.reorder(column => dir)
    when "tags"
      scope.reorder(primary_sector_name_order.public_send(dir), primary_audience_name_order.public_send(dir))
    when "workshop"
      # Sorts on the same text the column displays: a link's typed-in title wins over its workshop's.
      workshop_title = <<~SQL.squish
        (SELECT MIN(COALESCE(sw.external_workshop_title, w.title))
         FROM stories_workshops sw
         LEFT JOIN workshops w ON w.id = sw.workshop_id
         WHERE sw.story_id = stories.id)
      SQL
      scope.reorder(Arel.sql("#{workshop_title} #{dir == :asc ? "ASC" : "DESC"}"))
    when "author"
      scope.order_by_author(direction)
    when "organization"
      scope.left_joins(:organization)
           .reorder(Organization.arel_table[:name].public_send(dir))
    else
      scope.reorder(created_at: :desc)
    end
  end

  def primary_sector_name_order
    Arel.sql(<<~SQL.squish)
      (SELECT MIN(s.name)
       FROM sectorable_items si
       JOIN sectors s ON s.id = si.sector_id
       WHERE si.sectorable_type = 'Story' AND si.sectorable_id = stories.id AND si.is_primary = TRUE)
    SQL
  end

  def primary_audience_name_order
    primary_audience_names = Category.audiences
      .joins(:categorizable_items)
      .where(categorizable_items: { categorizable_type: "Story", is_primary: true })
      .where("categorizable_items.categorizable_id = stories.id")
      .select("MIN(categories.name)")
    Arel.sql("(#{primary_audience_names.to_sql})")
  end

  # Strong parameters
  def story_params
    params.require(:story).permit(
      :title, :rhino_body, :featured, :published, :publicly_visible, :publicly_featured, :funder_only, :story_share_carousel_position, :youtube_url, :website_url,
      :windows_type_id, :organization_id,
      :author_id, :co_author_id, :updated_by_id, :story_idea_id, :spotlighted_facilitator_id,
      :author_credit_preference, :co_author_credit_preference,
      category_ids: [],
      sector_ids: [],
      story_workshops_attributes: [ :id, :workshop_id, :external_workshop_title, :position, :_destroy ],
      primary_asset_attributes: [ :id, :file, :_destroy ],
      gallery_assets_attributes: [ :id, :file, :_destroy ],
      comments_attributes: [ :id, :topic, :body, :flagged, :_destroy ],
      notifications_attributes: Notification::PERMITTED_LOG_ATTRIBUTES,
    )
  end

  def set_story_attributes_from(idea)
    {
      story_idea_id: idea.id,
      rhino_body: idea.rhino_body,
      organization_id: idea.organization_id,
      story_workshops_attributes: story_workshops_attributes_from(idea),
      windows_type_id: idea.windows_type_id,
      youtube_url: idea.youtube_url,
      author_id: idea.author_id || idea.created_by&.person_id,
      author_credit_preference: idea.author_credit_preference,
      co_author_id: idea.co_author_id,
      co_author_credit_preference: idea.co_author_credit_preference,
      spotlighted_facilitator_id: idea.spotlighted_facilitator_id,
      funder_only: idea.funder_only
    }
  end

  def story_workshops_attributes_from(idea)
    idea.story_idea_workshops.map do |siw|
      { workshop_id: siw.workshop_id, external_workshop_title: siw.external_workshop_title, position: siw.position }
    end
  end
end
