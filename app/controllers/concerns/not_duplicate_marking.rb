# The "Not duplicates" button on a dedupe page, and its Undo. Includers implement
# #not_duplicate_model and render dedupes/_marked.
module NotDuplicateMarking
  extend ActiveSupport::Concern

  def dedupe_dismiss
    model = not_duplicate_model
    authorize! model, to: :dedupe?
    records = model.where(id: Array(params[:record_ids])).to_a
    label = model.model_name.human.pluralize.downcase
    return redirect_back_or_to url_for(action: :dedupe_index), alert: "Pick at least two #{label} to mark as not duplicates." if records.size < 2

    NotDuplicatePair.mark!(records)
    respond_to_dismissal records, "Marked #{records.size} #{label} as not duplicates. They won't be suggested together again."
  end

  def dedupe_restore
    authorize! not_duplicate_model, to: :dedupe?
    NotDuplicatePair.for_model(not_duplicate_model).find(params[:pair_id]).destroy!
    back = url_from(request.referer) || url_for(action: :dedupe_index, show_marked: "1")
    redirect_to "#{back}#not-duplicates", notice: "Unmarked. They can be suggested as duplicates again.", status: :see_other
  end

  private

  def respond_to_dismissal(_records, notice)
    redirect_back_or_to url_for(action: :dedupe_index), notice: notice
  end

  def load_marked_pairs(scope = not_duplicate_model)
    @show_marked = params[:show_marked].present?
    @marked = NotDuplicatePair.marked(scope)
    toggled = { event_id: params[:event_id].presence, show_marked: ("1" unless @show_marked) }.compact
    @marked_toggle_path = url_for(action: :dedupe_index, **toggled, anchor: "not-duplicates")
  end
end
