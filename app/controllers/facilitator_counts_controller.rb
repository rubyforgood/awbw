class FacilitatorCountsController < ApplicationController
  SHOW_OPTIONS = %w[facilitators programs].freeze

  def index
    authorize! Affiliation, to: :counts?
    @rows = FacilitatorCounts.new.rows
    @filemaker = FilemakerFacilitatorCounts.new
    @show = params[:show].presence_in(SHOW_OPTIONS)
  end
end
