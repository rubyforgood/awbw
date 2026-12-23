module Users
  class RolesController < ApplicationController
    before_action :set_user

    def update
      authorize! Role
      role = params[:role].to_s
      raise ActiveRecord::RecordNotFound unless Role::GLOBAL_ROLES.include?(role)

      AccountRoles.grant!(@user, role, by: current_user)
      (Role::GLOBAL_ROLES - [ "basic", role ]).each do |r|
        AccountRoles.end!(@user, r, reason: "Role changed", by: current_user)
      end

      respond_to do |format|
        format.html { redirect_back_or_to user_path(@user), notice: "Role updated." }
        format.turbo_stream { flash.now[:notice] = "Role updated." }
      end
    end

    def destroy
      authorize! Role
      role = params[:role].to_s
      raise ActiveRecord::RecordNotFound unless Role::GLOBAL_ROLES.include?(role)

      @user.update!(super_user: false) if role == "super_admin"
      ended = AccountRoles.end!(@user, role, reason: "#{role.humanize} access removed", by: current_user)

      message = if ended || role != "basic"
        "#{role.humanize} access removed."
      else
        "Basic access stays while the account has higher access."
      end

      respond_to do |format|
        format.html { redirect_back_or_to user_path(@user), notice: message }
        format.turbo_stream do
          flash.now[:notice] = message
        end
      end
    end

    private

    def set_user
      @user = User.find(params[:user_id])
    end
  end
end
