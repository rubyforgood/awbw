class ApplicationDecorator < Draper::Decorator
  delegate_all

  # A browser date input blanks a value it can't display, so a rejected date shows the saved one.
  def picker_date(attr, fallback: nil)
    picker_value(attr, fallback)&.to_date&.iso8601
  end

  def picker_datetime(attr, fallback: nil)
    picker_value(attr, fallback)&.strftime("%Y-%m-%dT%H:%M")
  end

  def display_image
    return primary_asset.file if object.respond_to?(:primary_asset) && primary_asset&.file&.attached?
    return downloadable_asset.file if object.respond_to?(:downloadable_asset) && downloadable_asset&.file&.attached?
    return gallery_assets.first.file if object.respond_to?(:gallery_assets) && gallery_assets.first&.file&.attached?
    default_display_image
  end

  def default_display_image
    "theme_default.png"
  end

  def link_target
    h.polymorphic_path(object)
  end

  def published?
    object.respond_to?(:published?) ? object.published? : true
  end

  def external_link?
    false
  end

  private

  def picker_value(attr, fallback)
    value = object.implausible_edited_dates.include?(attr) ? object.attribute_in_database(attr) : object.public_send(attr)
    value || fallback
  end
end
