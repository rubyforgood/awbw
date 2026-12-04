module UsersHelper
  USERS_INDEX_STATE_KEYS = %i[search access confirmed inactive locked super_user invited authenticated sort direction page number_of_items_per_page].freeze

  # Carried on users-index links so user show can send the admin back to the same filtered page, at the row.
  def users_index_return_params(user)
    params.permit(*USERS_INDEX_STATE_KEYS).to_h.symbolize_keys.merge(return_to: "users", highlight: user.id)
  end

  def users_index_back_path
    state = params.permit(*USERS_INDEX_STATE_KEYS, :highlight).to_h.symbolize_keys
    users_path(state.merge(anchor: user_row_id(params[:highlight])))
  end

  def user_row_id(user_or_id)
    "user_row_#{user_or_id.try(:id) || user_or_id}"
  end
end
