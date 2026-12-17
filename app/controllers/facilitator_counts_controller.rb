class FacilitatorCountsController < ApplicationController
  def index
    authorize! Affiliation, to: :counts?
    @rows = FacilitatorCounts.new.rows
  end

  def reconcile
    authorize! Affiliation, to: :counts?
    @reconciliation = FacilitatorCountsReconciliation.new
  end
end
