class CommentDecorator < ApplicationDecorator
  include ::EventChippable
  delegate_all

  # Human-readable label for the record this comment was left on, used as the
  # source chip on the aggregated comment feeds. Shared with the combined feed's
  # chips via CommentsHelper so the two never drift.
  def source_label
    h.record_chip_label(commentable)
  end

  def source_title
    h.record_chip_title(commentable)
  end

  # Where the source chip links to — the record's edit page, shared with the
  # communication chips via CommentsHelper so both feeds behave the same.
  def source_path
    h.record_edit_path(commentable)
  end

  def source_theme
    h.record_theme(commentable)
  end

  def dedupe_label
    body.to_s.squish.truncate(ModelDeduper::SNIPPET_LENGTH, separator: " ")
  end

  # The person this comment is about: whoever its source chip names, or the person
  # behind any other record it's on (affiliation, author, …). nil for records that
  # belong to no one person, like an event or organization.
  def about_person
    h.record_chip_person(commentable) || person_behind_commentable
  end

  def author_name
    (updated_by || created_by)&.full_name || "System"
  end

  def timestamp
    created_at.strftime("%-m/%-d/%Y %-I:%M %p")
  end

  def last_editor
    updated_by || created_by
  end

  def edited_timestamp
    updated_at.strftime("%-m/%-d/%Y %-I:%M %p")
  end

  def type_chip(**options)
    content = h.safe_join([ h.content_tag(:i, "", class: "fa-solid fa-comment", "aria-hidden": "true"), "Com't" ], " ")
    chip_class = "inline-flex min-w-18 shrink-0 items-center justify-center gap-1 rounded #{DomainTheme.bg_class_for(:comments, intensity: 100)} px-1.5 py-0.5 text-xs font-medium #{DomainTheme.text_class_for(:comments, intensity: 800)}"
    h.content_tag(:span, content, { class: chip_class, title: "Comment" }.merge(options))
  end

  # The Event this comment is about, resolved through its commentable (an event
  # registration, CE registration, or scholarship). nil for non-event comments.
  def event
    event_registration&.event
  end

  private

  def person_behind_commentable
    case commentable
    when User, Affiliation, TopicSubscription, FormSubmission, Payment then commentable.person
    when StaffTagging then commentable.staff_taggable if commentable.staff_taggable.is_a?(Person)
    when Grant then commentable.funder if commentable.funder.is_a?(Person)
    when GrantPeriod then commentable.grant&.funder if commentable.grant&.funder.is_a?(Person)
    else commentable.author_person if commentable.respond_to?(:author_person)
    end
  end

  # Root record the shared event chip resolves a registration/event from.
  def event_chip_record
    commentable
  end
end
