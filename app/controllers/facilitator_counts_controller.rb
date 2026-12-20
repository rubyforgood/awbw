class FacilitatorCountsController < ApplicationController
  SHOW_OPTIONS = %w[facilitators programs].freeze

  def index
    authorize! Affiliation, to: :counts?
    @rows = FacilitatorCounts.new.rows
    @show = params[:show].presence_in(SHOW_OPTIONS)
    @filemaker = FilemakerFacilitatorCounts.new if params[:filemaker] == "1"
  end
end
