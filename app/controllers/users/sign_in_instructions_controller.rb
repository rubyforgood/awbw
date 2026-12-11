module Users
  class SignInInstructionsController < ApplicationController
    before_action :set_user

    def create
      authorize! @user, to: :send_sign_in_instructions?

      result = GrantAndNotify.call(user: @user, sender: current_user)

      redirect_to user_path(@user), **flash_for(result)
    end

    private

    def set_user
      @user = User.find(params[:user_id])
    end

    def flash_for(result)
      result.sent? ? { notice: success_message(result) } : { alert: failure_message(result) }
    end

    def success_message(result)
      case result.status
      when :created then "Account created and sign-in link sent to #{result.user.email}."
      when :restored then "Access restored and sign-in link sent to #{result.user.email}."
      else "Sign-in link sent to #{result.user.email}."
      end
    end

    def failure_message(result)
      email = result.user&.email || @user.email

      case result.status
      when :inactive then "#{email} is inactive — reactivate it before sending a sign-in link."
      when :locked then "#{email} is locked — unlock it before sending a sign-in link."
      when :no_email then "This account has no email address."
      else "A sign-in link could not be sent to #{email}."
      end
    end
  end
end
