# What one grant (or one of its periods) made possible, for the funder impact pages:
# the people it funded, the trainings they attended, and the stories they shared back.
# A recipient's stories are the ones they authored or co-authored on or after their first award.
class GrantShowcase
  def initialize(grant, period: nil)
    @grant = grant
    @period = period
  end

  def periods
    @grant.grant_periods
  end

  def scholarships
    @scholarships ||= Scholarship.not_declined
      .where(grant_period: @period || periods)
      .includes(:grant_period, :allocation, recipient: [ { avatar_attachment: :blob }, { event_registrations: :event }, { affiliations: :organization } ])
      .order(:created_at, :id)
      .to_a
  end

  def recipients
    scholarships_by_recipient.keys
  end

  def recipient(id)
    recipients.find { |person| person.id.to_s == id.to_s }
  end

  def scholarships_for(person)
    scholarships_by_recipient.fetch(person, [])
  end

  def funded_cents
    (@period ? [ @period ] : periods).sum { |period| period.amount_cents.to_i }
  end

  def awarded_cents
    scholarships.sum { |scholarship| scholarship.amount_cents.to_i }
  end

  def trainings
    scholarships.filter_map(&:event).uniq
  end

  def event_for(person)
    scholarships_for(person).filter_map(&:event).first
  end

  # The application behind the person's award, from whichever of their scholarships has one answered.
  def application_for(person)
    (@applications ||= {}).fetch(person.id) do
      @applications[person.id] = scholarships_for(person).filter_map(&:event).uniq
        .map { |event| ScholarshipApplication.new(event:, person:) }
        .find(&:answered?)
    end
  end

  def stories
    recipients.flat_map { |person| stories_for(person) }.uniq
  end

  def stories_for(person)
    first_award = scholarships_for(person).map(&:created_at).min
    return [] unless first_award

    candidate_stories.select do |story|
      [ story.author_id, story.co_author_id ].include?(person.id) && story.created_at >= first_award.beginning_of_day
    end
  end

  private

  def scholarships_by_recipient
    @scholarships_by_recipient ||= scholarships.group_by(&:recipient)
  end

  def candidate_stories
    @candidate_stories ||= begin
      recipient_ids = recipients.map(&:id)
      Story.where(author_id: recipient_ids).or(Story.where(co_author_id: recipient_ids))
        .where("stories.published = ? OR stories.funder_only = ?", true, true)
        .includes(:rich_text_rhino_body, :author, :co_author, primary_asset: { file_attachment: :blob })
        .order(created_at: :desc)
        .to_a
    end
  end
end
