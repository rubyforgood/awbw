# One newest-first feed of comments and communications. Scoped to a single person
# when `person_id` is given (everything said to or about them — the aggregated
# comments plus the communications addressed to any of their email addresses),
# and otherwise a unified index across everyone. Staff-only, since comments are
# internal notes (CommentPolicy#manage? = admin).
class CommentsAndCommunicationsController < ApplicationController
  include AhoyTracking

  def index
    authorize! Comment, to: :manage?
    authorize! Notification, to: :index?

    @person = Person.find(params[:person_id]).decorate if params[:person_id].present?
    @record_targets = helpers.person_record_targets(@person) if @person

    if turbo_frame_request?
      feed = PersonCommentAndCommunicationAggregator.new(@person, params)
      @total_count = feed.total_count
      @single_entry = feed.single_entry?
      if feed.grouped?
        @groups = feed.grouped_paginate(params[:page], 20)
        count = feed.subject_group_count
        @count_display = "#{helpers.number_with_delimiter(count)} #{'subject'.pluralize(count)}"
      else
        @entries = feed.paginate(params[:page], 20)
        shown = @entries.total_entries
        @count_display = count_display(shown, @total_count)
      end
      entries = @groups ? @groups.flat_map(&:entries) : @entries
      FeedRecordPreloader.new(entries).call
      ActiveRecord::Associations::Preloader.new(records: entries.grep(Notification), associations: :person).call
      render :comments_and_communications_results
    else
      feed = PersonCommentAndCommunicationAggregator.new(@person)
      @total_count = feed.total_count
      @flagged_count = feed.flagged_count
      if @person
        @new_comment = Comment.new
        @new_notification = Notification.new
      end
      track_view("person_comments_and_communications", { person_id: @person&.id })
    end
  end

  # The composers for the everyone feed, loaded into a Turbo frame once a person
  # is picked — the same add-a-note / log-a-communication controls the person feed
  # renders inline, now scoped to the chosen person and their filing targets.
  def composers
    authorize! Comment, to: :manage?
    authorize! Notification, to: :index?

    @person = Person.find(params[:person_id]).decorate if params[:person_id].present?
    @new_comment = Comment.new
    @new_notification = Notification.new
    @record_targets = @person ? helpers.person_record_targets(@person) : []
  end

  def show
    @record = GlobalID::Locator.locate_signed(params[:id])
    raise ActiveRecord::RecordNotFound unless @record

    authorize! @record, to: :manage?

    comments = authorized_scope(@record.comments, with: CommentPolicy)
      .includes(:commentable, created_by: :person, updated_by: :person).to_a
    communications = authorized_scope(@record.communications_scope, with: NotificationPolicy)
      .includes(:noticeable, sender: :person).to_a

    @entries = (comments + communications)
      .sort_by { |entry| entry.created_at || Time.current }
      .reverse
      .paginate(page: params[:page], per_page: 5)
  end
end
