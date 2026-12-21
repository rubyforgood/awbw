module DateInputHelper
  INPUT_FORMATS = { date: "%Y-%m-%d", datetime: "%Y-%m-%dT%H:%M" }.freeze

  def date_input_bounds(type = :date)
    { min: PlausibleDate::RANGE.min.beginning_of_day, max: PlausibleDate::RANGE.max.end_of_day }
      .transform_values { |time| time.strftime(INPUT_FORMATS.fetch(type)) }
  end

  # A date input blanks a value it can't display, so a rejected date shows the saved one.
  def date_input_attrs(record, attr, type: :date, fallback: nil)
    value = if PlausibleDate.rejected_attributes(record).include?(attr.to_s)
      record.attribute_in_database(attr)
    else
      record.public_send(attr)
    end
    { value: (value || fallback)&.strftime(INPUT_FORMATS.fetch(type)), **date_input_bounds(type) }
  end
end
