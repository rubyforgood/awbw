module Organizations
  class SnapshotsController < ApplicationController
    before_action :set_organization

    def show
      authorize! @organization, to: :snapshot?
      @snapshot = OrganizationSnapshot.new(@organization)

      respond_to do |format|
        format.turbo_stream
        format.html
      end
    end

    private

    def set_organization
      @organization = Organization.find(params[:organization_id])
    end
  end
end
