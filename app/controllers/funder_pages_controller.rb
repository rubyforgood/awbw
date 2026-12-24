# A funder's private impact pages, opened by the slug URL like a registration ticket.
# The people's applications and stories also need the funder's access code (admins skip it).
class FunderPagesController < ApplicationController
  include SearchEngineHideable

  skip_before_action :authenticate_user!
  authorize :slug, through: :funder_slug
  authorize :access_code, through: :funder_access_code
  before_action :noindex!
  before_action :set_funder_link
  rate_limit to: 10, within: 1.minute, only: :unlock,
             with: -> { redirect_back_or_to funder_page_path(params[:slug]), alert: "Too many tries. Wait a minute and try again." }

  # A funder with one grant lands straight on it; with several, on a list of them.
  def show
    authorize! @funder_link
    @grants = @funder_link.grants.includes(:funder, grant_periods: { scholarships: :recipient }).by_name.to_a
    return render_grant(@grants.first) if @grants.one?

    @scholarships = @grants.flat_map { |grant| grant.grant_periods.flat_map(&:scholarships) }.reject(&:agreement_declined?)
    render layout: "funders"
  end

  def grant
    authorize! @funder_link, to: :show?
    render_grant(@funder_link.grants.find(params[:grant_id]))
  end

  def person
    authorize! @funder_link, to: :show?
    @grant = @funder_link.grants.includes(:funder, :grant_periods).find(params[:grant_id])
    @showcase = GrantShowcase.new(@grant)
    @recipient = @showcase.recipient(params[:person_id])
    raise ActiveRecord::RecordNotFound unless @recipient

    @scholarships = @showcase.scholarships_for(@recipient)
    if allowed_to?(:read_people?, @funder_link)
      @event = @showcase.event_for(@recipient)
      @application = @showcase.application_for(@recipient)
      @stories = @showcase.stories_for(@recipient)
    end
    render layout: "funders"
  end

  def unlock
    authorize! @funder_link
    return_to = url_from(params[:return_to]) || funder_page_path(@funder_link.slug)
    if @funder_link.code_matches?(params[:access_code])
      session[:funder_access_codes] = (session[:funder_access_codes] || {}).merge(@funder_link.slug => FunderLink.normalize_code(params[:access_code]))
      redirect_to return_to
    else
      redirect_to return_to, alert: "That code didn't match. Check your thank-you note and try again."
    end
  end

  private

  def render_grant(grant)
    @grant = Grant.includes(:funder, :grant_periods).find(grant.id)
    @period = @grant.grant_periods.find { |period| period.id.to_s == params[:period_id] }
    @showcase = GrantShowcase.new(@grant, period: @period)
    @single_grant = @funder_link.grants.one?
    render :grant, layout: "funders"
  end

  def set_funder_link
    @funder_link = FunderLink.includes(:funder).find_by!(slug: params[:slug])
  end

  def funder_slug
    params[:slug]
  end

  def funder_access_code
    session.dig(:funder_access_codes, params[:slug])
  end
end
