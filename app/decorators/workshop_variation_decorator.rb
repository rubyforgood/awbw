class WorkshopVariationDecorator < ApplicationDecorator
  def detail(length: nil)
    length ? description&.truncate(length) : description
  end

  def default_display_image
    return workshop.primary_asset.file if workshop.respond_to?(:primary_asset) && workshop.primary_asset&.file&.attached?
    "workshop_default.jpg"
  end
end
