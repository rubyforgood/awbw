class FacilitatorCountsController < ApplicationController
  def index
    authorize! Affiliation, to: :counts?
    @rows = FacilitatorCounts.new.rows
    @filemaker = FilemakerFacilitatorCounts.new
  end
end
