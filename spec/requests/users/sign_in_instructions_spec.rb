require "rails_helper"

RSpec.describe "User sign-in instructions", type: :request do
  describe "POST /users/:user_id/sign_in_instructions" do
    context "as an admin" do
      before { sign_in create(:user, :admin) }

      it "grants basic and sends a sign-in link" do
        target = create(:user, :no_basic)

        expect {
          post user_sign_in_instructions_path(target)
        }.to have_enqueued_mail(PasswordlessMailer, :sign_in)

        expect(response).to redirect_to(user_path(target))
        expect(target.reload).to be_basic_access
        expect(flash[:notice]).to include("Sign-in link sent")
      end

      it "sends to an existing account without changing access" do
        target = create(:user)

        post user_sign_in_instructions_path(target)

        expect(response).to redirect_to(user_path(target))
        expect(flash[:notice]).to include("Sign-in link sent")
      end

      it "refuses a locked account" do
        target = create(:user, :locked)

        post user_sign_in_instructions_path(target)

        expect(response).to redirect_to(user_path(target))
        expect(flash[:alert]).to include("locked")
      end
    end

    context "as a regular user" do
      it "does not send a link" do
        sign_in create(:user)
        target = create(:user)

        expect {
          post user_sign_in_instructions_path(target)
        }.not_to have_enqueued_mail(PasswordlessMailer, :sign_in)

        expect(response).to redirect_to(root_path)
      end
    end
  end
end
