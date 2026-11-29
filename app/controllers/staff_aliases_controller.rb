class StaffAliasesController < ApplicationController
  def index
    authorize!
    @staff_aliases = StaffAlias.includes(user: :person).order(:ignored, :name)
    @app_organization = Setting.app_organization
  end
end
