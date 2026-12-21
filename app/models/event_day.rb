# One day's own start and end time on a multi-day event whose days don't all run
# the same hours. Keyed by day_number (1 = the event's first day) so the times
# follow the day when the event's dates move; starts_at/ends_at land on that
# day's date and only their time of day is read back.
class EventDay < ApplicationRecord
  belongs_to :event, inverse_of: :event_days
  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :updated_by, class_name: "User", optional: true

  attr_writer :start_time, :end_time

  validates :day_number, numericality: { only_integer: true, greater_than: 0 }
  validate :times_present
  validate :ends_after_start

  def start_time
    @start_time || starts_at&.in_time_zone(Time.zone)&.strftime("%H:%M")
  end

  def end_time
    @end_time || ends_at&.in_time_zone(Time.zone)&.strftime("%H:%M")
  end

  def place_on(date)
    self.starts_at = time_on(date, start_time)
    self.ends_at = time_on(date, end_time)
  end

  private

  def time_on(date, time)
    Time.zone.parse("#{date} #{time}") if time.present?
  end

  # On :base and phrased as a whole sentence: these reach the admin through the
  # event's nested attributes, which prefixes anything keyed to an attribute.
  def times_present
    return if starts_at.present? && ends_at.present?

    errors.add(:base, "Day #{day_number} needs a start and end time.")
  end

  def ends_after_start
    return if starts_at.blank? || ends_at.blank? || ends_at > starts_at || implausible_edited_dates.any?

    errors.add(:base, "Day #{day_number} must end after it starts.")
  end
end
