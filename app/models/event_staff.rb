class EventStaff < ApplicationRecord
  belongs_to :event
  belongs_to :person
  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :updated_by, class_name: "User", optional: true

  validates :person_id, uniqueness: { scope: :event_id, message: "is already staff on this event" }
  validates :title, length: { maximum: 255 }

  normalizes :bio, with: ->(value) { value&.strip.presence }

  scope :ordered_by_name, -> {
    joins(:person).order(Arel.sql("people.first_name, people.last_name"))
  }

  def self.search_by_params(params, with_requests: false)
    results = all
    results = results.where(event_id: params[:event_id]) if params[:event_id].present?
    if params[:person_query].present?
      results = results.where(person: Person.remote_search(params[:person_query], with_requests:).reorder(nil))
    end
    results = results.where("event_staffs.title LIKE ?", "%#{sanitize_sql_like(params[:title])}%") if params[:title].present?
    results = results.where(expected_to_attend: params[:expected_to_attend] == "yes") if params[:expected_to_attend].present?
    results
  end

  # Bio shown on the public staff page. A per-event bio overrides the person's
  # profile bio; otherwise fall back to the profile bio when the person allows
  # it to be shown.
  def public_bio
    return bio if bio.present?
    person.bio if person&.profile_show_bio?
  end
end
