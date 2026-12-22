module MergeNotesHelper
  # A "Before you merge" note: its lead line, then each item as an indented sub-bullet.
  def merge_note(lead, items)
    safe_join([ lead, merge_note_list(items, "list-[circle]") ])
  end

  # "Label: text" with the label bold, e.g. "Stops working: …".
  def merge_note_item(label, text)
    safe_join([ content_tag(:span, "#{label}: ", class: "font-semibold"), text ])
  end

  def merge_note_list(items, marker_class)
    content_tag(:ul, class: "mt-1 ml-10 #{marker_class}") do
      safe_join(items.compact.map { |item| content_tag(:li, item, class: "mt-1") })
    end
  end
end
