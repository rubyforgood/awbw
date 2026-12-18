module WorkshopsHelper
  def workshop_applied_filters
    [
      *WindowsType.where(id: checked_workshop_filter_ids(:windows_types)).map(&:short_name),
      *Category.where(id: checked_workshop_filter_ids(:categories)).pluck(:name),
      *Sector.where(id: checked_workshop_filter_ids(:sectors)).pluck(:name),
      *Array(params[:category_names_all]).flat_map { |names| names.to_s.split("--") }.map(&:strip),
      *applied_visibility_filter_labels(Workshop, admin: allowed_to?(:manage?, Workshop), authenticated: user_signed_in?),
      ("Windows audience: #{params[:windows_type_name]}" if params[:windows_type_name].present?),
      ("Title: #{params[:title]}" if params[:title].present?),
      ("Author: #{params[:author_name]}" if params[:author_name].present?),
      ("Full-text: #{params[:query]}" if params[:query].present?)
    ].compact_blank.uniq.sort
  end

  private

  def checked_workshop_filter_ids(param_name)
    filter = params[param_name]
    return [] unless filter.respond_to?(:to_unsafe_h)

    filter.to_unsafe_h.values.compact_blank
  end
end
