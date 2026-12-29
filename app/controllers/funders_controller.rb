class FundersController < ApplicationController
  def index
    authorize! Grant, to: :showcase?
    grants = Grant.where.not(id: Grant.self_funded_ids)
      .includes(:funder, grant_periods: { scholarships: :recipient })
      .by_name
    @grants_by_funder = grants.group_by(&:funder).sort_by { |funder, _| funder_sort_name(funder) }
    @scholarships = grants.flat_map { |grant| grant.grant_periods.flat_map(&:scholarships) }.reject(&:agreement_declined?)
    @funded_cents = grants.sum { |grant| grant.grant_periods.sum { |period| period.amount_cents.to_i } }
    @links = @grants_by_funder.to_h { |funder, _| [ funder, FunderLink.for(funder) ] }
    render layout: "funders"
  end

  private

  def funder_sort_name(funder)
    (funder.try(:name) || funder.try(:full_name)).to_s.downcase
  end
end
