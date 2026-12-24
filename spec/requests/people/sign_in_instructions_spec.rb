require "rails_helper"

RSpec.describe "Person sign-in instructions", type: :request do
  describe "POST /people/:person_id/sign_in_instructions" do
    context "as an admin" do
      before { sign_in create(:user, :admin) }

      it "creates an account and sends the link for a person without one" do
        person = create(:person_without_user, email: "new-person@example.com")

        expect {
          post person_sign_in_instructions_path(person)
        }.to change(User, :count).by(1)
          .and have_enqueued_mail(PasswordlessMailer, :sign_in)

        expect(response).to redirect_to(person_path(person))
        expect(person.reload.user).to be_basic_access
        expect(flash[:notice]).to include("Account created and sign-in link sent")
      end

      it "sends the link to a person who already has an account" do
        person = create(:person)

        expect {
          post person_sign_in_instructions_path(person)
        }.to have_enqueued_mail(PasswordlessMailer, :sign_in)

        expect(response).to redirect_to(person_path(person))
        expect(flash[:notice]).to include("Sign-in link sent")
      end

      it "refuses a locked account" do
        person = create(:person, user: create(:user, :locked))

        post person_sign_in_instructions_path(person)

        expect(response).to redirect_to(person_path(person))
        expect(flash[:alert]).to include("locked")
      end

      it "refuses a person without an email" do
        person = create(:person_without_user, email: nil, email_2: nil)

        post person_sign_in_instructions_path(person)

        expect(response).to redirect_to(person_path(person))
        expect(flash[:alert]).to include("Add an email address")
      end
    end

    context "as a regular user" do
      it "does not send a link" do
        sign_in create(:user)
        person = create(:person)

        expect {
          post person_sign_in_instructions_path(person)
        }.not_to have_enqueued_mail(PasswordlessMailer, :sign_in)

        expect(response).to redirect_to(root_path)
      end
    end
  end
end
