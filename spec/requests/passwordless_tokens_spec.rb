require "rails_helper"

RSpec.describe "Passwordless tokens", type: :request do
  let(:user) { create(:user, :unconfirmed) }

  before { AccountRoles.grant!(user, :basic) }

  describe "POST /passwordless_tokens" do
    it "issues a token and emails it to a user with access" do
      expect {
        post passwordless_tokens_path, params: { email: user.email }
      }.to change {
        user.passwordless_tokens.count
      }.by(1).and have_enqueued_job(ActionMailer::MailDeliveryJob)

      expect(response).to have_http_status(:redirect)
      follow_redirect!
      expect(response.body).to include("Check your email")
    end

    it "renders the code in the delivered email" do
      issued = PasswordlessToken.issue!(user: user)
      issued.update_columns(created_at: (PasswordlessToken::RESEND_THROTTLE + 1.minute).ago)
      allow(PasswordlessToken).to receive(:issue!).and_return(issued)

      perform_enqueued_jobs do
        post passwordless_tokens_path, params: { email: user.email }
      end

      mail = ActionMailer::Base.deliveries.last
      expect(mail.body.encoded).to include(issued.token)
      expect(mail.body.encoded).to include(
        confirm_passwordless_token_path(identifier: issued.identifier, token: issued.token)
      )
    end

    it "does not reveal whether an account exists" do
      expect {
        post passwordless_tokens_path, params: { email: "nobody@example.com" }
      }.not_to have_enqueued_job(ActionMailer::MailDeliveryJob)

      expect(response).to have_http_status(:redirect)
      follow_redirect!
      expect(response.body).to include("Check your email")
    end

    it "does not issue a token to a user without access" do
      no_access = create(:user)

      expect {
        post passwordless_tokens_path, params: { email: no_access.email }
      }.not_to change {
        no_access.passwordless_tokens.count
      }
    end
  end

  describe "GET /passwordless_tokens/:identifier" do
    it "renders the waiting page for a guest" do
      token = PasswordlessToken.issue!(user: user)

      get passwordless_token_path(identifier: token.identifier, email: user.email)

      expect(response).to be_successful
      expect(response.body).to include("Check your email")
    end

    it "redirects the waiting page once the session is signed in" do
      token = PasswordlessToken.issue!(user: user)
      user.update!(confirmed_at: Time.current)
      sign_in user

      get passwordless_token_path(identifier: token.identifier, email: user.email)

      expect(response).to redirect_to(root_path)
    end

    it "sends the waiting page to the originally requested page" do
      token = PasswordlessToken.issue!(user: user)

      get change_password_path
      expect(response).to redirect_to(new_user_session_path)

      user.update!(confirmed_at: Time.current)
      patch submit_passwordless_token_path(identifier: token.identifier, token: token.token)
      expect(response).to redirect_to(change_password_path)

      get passwordless_token_path(identifier: token.identifier, email: user.email)
      expect(response).to redirect_to(change_password_path)
    end
  end

  describe "GET /passwordless_tokens/:identifier/:token" do
    it "renders the confirmation page without signing in" do
      token = PasswordlessToken.issue!(user: user)

      get confirm_passwordless_token_path(identifier: token.identifier, token: token.token)

      expect(response).to be_successful
      expect(response.body).to include("Sign in as")
      expect(controller.current_user).to be_nil
    end

    it "still renders the confirmation page for a signed-in user" do
      token = PasswordlessToken.issue!(user: user)
      user.update!(confirmed_at: Time.current)
      sign_in user

      get confirm_passwordless_token_path(identifier: token.identifier, token: token.token)

      expect(response).to be_successful
      expect(response.body).to include("Sign in as")
    end

    it "renders the expired page for an already-claimed token" do
      token = PasswordlessToken.issue!(user: user)
      token.claim!(token.token)

      get confirm_passwordless_token_path(identifier: token.identifier, token: token.token)

      expect(response).to be_successful
      expect(response.body).to include("invalid or has expired")
      expect(response.body).not_to include("Sign in as")
      expect(controller.current_user).to be_nil
    end

    it "rejects an invalid token without signing in" do
      token = PasswordlessToken.issue!(user: user)

      get confirm_passwordless_token_path(identifier: token.identifier, token: "AAAAAA")

      expect(response).to be_successful
      expect(response.body).to include("invalid or has expired")
      expect(controller.current_user).to be_nil
    end
  end

  describe "PATCH /passwordless_tokens/:identifier/:token" do
    it "confirms and signs the user in, claiming the token" do
      token = PasswordlessToken.issue!(user: user)

      patch submit_passwordless_token_path(identifier: token.identifier, token: token.token)

      expect(response).to redirect_to(root_path)
      follow_redirect!
      expect(controller.current_user).to eq(user)
      expect(token.reload.claimed_at).to be_present
      expect(user.reload.confirmed_at).to be_present
    end

    it "rejects a wrong token" do
      token = PasswordlessToken.issue!(user: user)
      wrong = token.token == "AAAAAA" ? "BBBBBB" : "AAAAAA"

      patch submit_passwordless_token_path(identifier: token.identifier, token: wrong)

      expect(response).to have_http_status(:unprocessable_content)
      expect(controller.current_user).to be_nil
      expect(token.reload).to be_available
    end
  end

  describe "PATCH /passwordless_tokens/:identifier" do
    it "signs in with the code form" do
      token = PasswordlessToken.issue!(user: user)

      patch verify_passwordless_token_path(identifier: token.identifier), params: { token: token.token }

      expect(response).to redirect_to(root_path)
      expect(token.reload.claimed_at).to be_present
    end
  end
end
