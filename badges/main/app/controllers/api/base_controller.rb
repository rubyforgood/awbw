module Api
  class BaseController < ActionController::API
    skip_before_action :track_ahoy_visit
    skip_around_action :set_ahoy_request_store
  end
end
