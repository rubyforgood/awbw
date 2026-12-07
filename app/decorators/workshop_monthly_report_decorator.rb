class WorkshopMonthlyReportDecorator < ApplicationDecorator
  PLACEHOLDER_ANSWERS = %w[na n/a none 0 -].freeze

  def other_sector_text
    text = other_sector_description.to_s.strip
    text unless text.blank? || PLACEHOLDER_ANSWERS.include?(text.downcase)
  end
end
