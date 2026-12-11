class PasswordlessTokensController < ApplicationController
  skip_before_action :authenticate_user!
  skip_verify_authorized
  rate_limit to: 10, within: 1.minute, only: :create
  rate_limit to: 20, within: 1.minute, only: :update

  def create
    email = params[:email].to_s.strip.downcase
    user = User.find_by(email: email)
    record = nil

    if user&.can_receive_sign_in_link?
      existing = user.passwordless_tokens.available.order(created_at: :desc).first
      record = if existing && existing.created_at > PasswordlessToken::RESEND_THROTTLE.ago
        existing
      else
        PasswordlessToken.issue!(user: user, ip: request.remote_ip).tap do |issued|
          PasswordlessMailer.sign_in(issued, token: issued.token).deliver_later
        end
      end
    end

    redirect_to passwordless_token_path(identifier: record&.identifier || SecureRandom.uuid)
  end

  def show
    if current_user && params[:token].blank?
      return redirect_to(session.delete(:passwordless_return_to) || stored_location_for(:user) || root_path)
    end

    @identifier = params[:identifier]
    @token_value = params[:token].presence

    render :show
  end

  def update
    @identifier = params[:identifier]
    @record = PasswordlessToken.find_by(identifier: @identifier)
    token = params[:token]

    if @record&.user&.can_receive_sign_in_link? && @record.claim!(token)
      complete_sign_in(@record, remember: params[:remember_me] == "1")
    else
      @token_value = nil
      flash.now[:alert] = "That sign-in code is invalid or expired. Request a new one."
      render :show, status: :unprocessable_content
    end
  end

  private

  def complete_sign_in(record, remember: false)
    user = record.user

    if user.pending_reconfirmation? || (user.confirmed_at.nil? && user.unconfirmed_email.blank?)
      unless user.confirm
        flash[:alert] = "That email address is already in use. Ask an admin to update it."
        redirect_to new_user_session_path
        return
      end
    end

    user.remember_me = remember
    sign_in(user)
    destination = stored_location_for(:user) || root_path
    session[:passwordless_return_to] = destination
    Turbo::StreamsChannel.broadcast_refresh_to("passwordless_token_#{record.identifier}")
    redirect_to destination
  end
end
