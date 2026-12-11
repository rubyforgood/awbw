module Users
  class RolesController < ApplicationController
    MANAGED_ROLES = %w[basic super_admin].freeze

    before_action :set_user

    def create
      authorize! Role

      @user.update!(super_user: true) if managed_role == "super_admin"
      AccountRoles.grant!(@user, managed_role, by: current_user)
      @user.reload

      respond_to do |format|
        format.html { redirect_back_or_to user_path(@user), notice: "#{managed_role.humanize} access added." }
        format.turbo_stream do
          flash.now[:notice] = "#{managed_role.humanize} access added."
          render :change
        end
      end
    end

    def destroy
      authorize! Role

      @user.update!(super_user: false) if managed_role == "super_admin"
      ended = AccountRoles.end!(@user, managed_role, reason: "#{managed_role.humanize} access removed", by: current_user)
      @user.reload

      message = if ended || managed_role != "basic"
        "#{managed_role.humanize} access removed."
      else
        "Basic access stays while the account has higher access."
      end

      respond_to do |format|
        format.html { redirect_back_or_to user_path(@user), notice: message }
        format.turbo_stream do
          flash.now[:notice] = message
          render :change
        end
      end
    end

    private

    def set_user
      @user = User.find(params[:user_id])
    end

    def managed_role
      raise ActiveRecord::RecordNotFound unless MANAGED_ROLES.include?(params[:role])

      params[:role]
    end
  end
end
