class WorkshopsController < ApplicationController
  include AhoyTracking, TagAssignable, MentionableScopable, Dedupable

  skip_before_action :authenticate_user!, only: [ :index, :show ]

  def index
    authorize!
    @author = Person.find_by(id: params[:author_id]) if params[:author_id].present?
    @organization = Organization.find_by(id: params[:organization_id]) if params[:organization_id].present?
    @category_types = CategoryType.published.general.order(:name).decorate
    @sectors        = Sector.published.order(:name)
    @windows_types  = WindowsType.all

    if turbo_frame_request?
      search_service = WorkshopSearchService.new(params, user: current_user).call
      @sort = search_service.sort

      track_index_intent(Workshop, search_service.workshops, params)

      @workshops = authorized_scope(search_service.workshops.with_author_credit
                                                  .includes(:categories, :windows_type, :bookmarks, :organization,
                                                            created_by: [ :person ], primary_asset: [ :file_attachment ]))
                                                  .paginate(page: params[:page], per_page: params[:per_page] || 12)

      render :workshops_results
    else
      @sort = params[:sort].presence || "title"
      render :index
    end
  end

  def new
    if params[:workshop_idea_id].present?
      workshop_idea = WorkshopIdea.find(params[:workshop_idea_id])
      @workshop = WorkshopFromIdeaService.new(workshop_idea, user: current_user).call
      authorize! @workshop
    else
      @workshop = Workshop.new
      authorize! @workshop
    end
    set_form_variables
  end

  def create
    @workshop = current_user.workshops.build(workshop_params)
    @workshop.author ||= @workshop.workshop_idea&.author_person
    authorize! @workshop

    success = false

    Workshop.transaction do
      if @workshop.save
        just_published = @workshop.saved_change_to_published?(to: true)
        assign_associations(@workshop)
        @workshop.attach_assets_from_idea! if params[:promote_idea_assets] == "true"
        notify_idea_published if just_published
        success = true
      end
    rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotSaved, ActiveRecord::RecordNotUnique => e
      log_workshop_error("creation", e)
      raise ActiveRecord::Rollback
    end

    if success
      flash[:notice] = "Workshop created successfully."
      redirect_to @workshop, status: :see_other
    else
      set_form_variables
      flash.now[:alert] = "Unable to save the workshop."
      render :new
    end
  end

  def edit
    @workshop = Workshop.find(params[:id])
    authorize! @workshop
    set_form_variables

    if turbo_frame_request?
      render :editor_lazy
    else
      render :edit
    end
  end

  def show
    if turbo_frame_request?
      @workshop = Workshop.find(params[:id]).decorate
      authorize! @workshop
      set_show
      render partial: "show_lazy", locals: { workshop: @workshop }
    else
      @workshop = Workshop.find(params[:id]).decorate
      authorize! @workshop
      track_view(@workshop)
      render :show
    end
  end

  def destroy
    @workshop = Workshop.find(params[:id])
    authorize! @workshop
    @workshop.destroy!
    redirect_to workshops_path, notice: "Workshop was successfully destroyed."
  end

  def update
    @workshop = Workshop.find(params[:id])
    authorize! @workshop
    success = false

    @workshop.assign_attributes(workshop_params)

    Workshop.transaction do
      if @workshop.save
        just_published = @workshop.saved_change_to_published?(to: true)
        assign_associations(@workshop)
        @workshop.attach_assets_from_idea! if params[:promote_idea_assets] == "true"
        notify_idea_published if just_published
        success = true
      end
    rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotSaved, ActiveRecord::RecordNotUnique => e
      log_workshop_error("update", e)
      raise ActiveRecord::Rollback
    end

    if success
      flash[:notice] = "Workshop updated successfully."
      redirect_to @workshop
    else
      set_form_variables
      flash[:alert] = "Unable to update the workshop."
      render :edit
    end
  end


  private

  # Workshops written in-house send nothing; only one that came from an idea has a submitter waiting to hear.
  def notify_idea_published
    return unless @workshop.workshop_idea
    return if @workshop.notifications.exists?(kind: %w[workshop_promoted workshop_promoted_fyi])

    NotificationServices::NotifyAuthors.call(record: @workshop, kind: :workshop_promoted)
    NotificationServices::CreateNotification.call(
      noticeable: @workshop,
      kind: :workshop_promoted_fyi,
      recipient_role: :admin,
      recipient_email: Setting.programs_email,
      notification_type: 0)
  end

  def set_show
    @quotes = Quote.where(workshop_id: @workshop.id).published
    @workshop_variations = authorized_scope(@workshop.workshop_variations)
                             .includes(:windows_type, :created_by, primary_asset: [ :file_attachment ])
                             .order(created_at: :desc)
    @workshop_stories = authorized_scope(@workshop.stories.distinct.with_author_credit)
                          .includes(:windows_type, :rich_text_rhino_body, :spotlighted_facilitator,
                                    primary_asset: [ :file_attachment ],
                                    gallery_assets: [ :file_attachment ])
                          .order(created_at: :desc)
    @sectors = @workshop.sectorable_items.map { |item| item.sector if item.sector.published? }.compact if @workshop.sectorable_items.any?
    @mentioners = authorized_scope_mentions(@workshop.mentioner_records_grouped)
    @mentionees = authorized_scope_mentions(@workshop.mentionee_records_grouped)
  end


  def set_form_variables
    potential_series = authorized_scope(Workshop.published).includes(:windows_type)
    potential_series = potential_series.where.not(id: @workshop.id) if @workshop.persisted?
    @potential_series_workshops = authorized_scope(potential_series).order(:title)
    @windows_types = WindowsType.all
    @organizations = authorized_scope(Organization.all, as: :currently_affiliated).order(:name).includes(:windows_type)
    @workshop_ideas = authorized_scope(WorkshopIdea.order(created_at: :desc))
                                  .map { |wi|
                                    [ "#{wi.created_at.strftime("%Y-%m-%d")
                                    } - (#{wi.created_by.full_name}): #{wi.title}", wi.id ] }
    @categories_grouped =
      Category
        .includes(:category_type)
        .published
        .order(:position, :name)
        .group_by(&:category_type)
        .select { |type, _| type.nil? || (type.published? && !type.story_specific? && !type.profile_specific?) }
        .sort_by { |type, _| type&.name.to_s.downcase }

    @sectors = Sector.published.order(:name)
    @submitted_sector_ids = submitted_tag_ids(:workshop, :sector_ids)
    @submitted_category_ids = submitted_tag_ids(:workshop, :category_ids)
    @age_range_comments = @workshop.persisted? ? @workshop.comments.where("body LIKE ?", "%[AGE_RANGE_DATA]%") : []

    @workshop.story_workshops.build if @workshop.story_workshops.blank?
    @workshop.build_primary_asset if @workshop.primary_asset.blank?
    @workshop.gallery_assets.build
  end

  def log_workshop_error(action, error)
    Rails.logger.error "Workshop #{action} failed: #{error.class} - #{error.message}\n#{error.backtrace.join("\n")}"
  end

  def dedupe_config
    {
      model_class: Workshop,
      domain: :workshops,
      candidate_finder: -> { WorkshopServices::DuplicateFinder.new.groups },
      editable_columns: %w[title full_name author_id featured published windows_type_id],
      belongs_to_options: -> { { "windows_type_id" => WindowsType.order(:name) } },
      remote_select_options: { "author_id" => "person" },
      deprecated_columns: %w[full_name],
      movable_attachments: %w[thumbnail header],
      preview_images: ->(workshop) {
        [ workshop.thumbnail, workshop.header, workshop.primary_asset&.file,
          *workshop.gallery_assets.map(&:file) ].compact.select(&:attached?)
      },
      field_notes: {
        "full_name" => "Legacy (not referenced). Credit a real person in Author below instead.",
        "author_id" => "Credited author — search any person."
      },
      record_extras: ->(workshop) {
        [ workshop.windows_type&.name, workshop.author&.name ].compact.join(" · ").presence
      }
    }
  end

  def workshop_params
    params.require(:workshop).permit(
      :title, :featured, :published,
      :full_name, :author_id, :windows_type_id, :workshop_idea_id, :organization_id, :author_credit_preference,
      :month, :year, :filemaker_code,
      :publicly_visible,
      :publicly_featured,

      :time_intro, :time_closing, :time_creation, :time_demonstration,
      :time_warm_up, :time_opening, :time_opening_circle,

      :closing, :closing_spanish,
      :creation, :creation_spanish,
      :demonstration, :demonstration_spanish,
      :extra_field, :extra_field_spanish,
      :introduction, :introduction_spanish,
      :materials, :materials_spanish,
      :misc1, :misc1_spanish,
      :misc2, :misc2_spanish,
      :notes, :notes_spanish,
      :objective, :objective_spanish,
      :opening_circle, :opening_circle_spanish,
      :optional_materials, :optional_materials_spanish,
      :setup, :setup_spanish,
      :tips, :tips_spanish,
      :timeframe_spanish,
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

      category_ids: [],
      sector_ids: [],
      primary_asset_attributes: [ :id, :file, :_destroy ],
      gallery_assets_attributes: [ :id, :file, :_destroy ],
      workshop_series_children_attributes: [ :id, :workshop_child_id, :workshop_parent_id, :theme_name,
                                            :series_description, :series_description_spanish,
                                            :position, :_destroy ],
      story_workshops_attributes: [ :id, :story_id, :external_workshop_title, :position, :_destroy ],
      comments_attributes: [ :id, :topic, :body, :flagged, :_destroy ],
      notifications_attributes: Notification::PERMITTED_LOG_ATTRIBUTES
    )
  end
end
