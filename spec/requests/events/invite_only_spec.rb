require "rails_helper"

RSpec.describe "Invite-only events", type: :request do
  let(:event) { create(:event, :published, :publicly_visible, :invite_only, cost_cents: 0, public_registration_enabled: false) }
  let(:user) { create(:user, :with_person) }

  describe "GET show" do
    it "turns away a signed-in user without the invite" do
      sign_in user

      get event_path(event)

      expect(response).to redirect_to(root_path)
    end

    it "opens with the invite link and stays open for the session" do
      get event_path(event, invite: event.invite_token)
      expect(response).to have_http_status(:ok)

      get event_path(event)
      expect(response).to have_http_status(:ok)
    end

    it "turns away a wrong token" do
      get event_path(event, invite: "not-the-token")

      expect(response).to redirect_to(root_path)
    end

    it "opens for a registrant arriving from their ticket" do
      registration = create(:event_registration, event: event, registrant: user.person)

      get event_path(event, reg: registration.slug)

      expect(response).to have_http_status(:ok)
    end

    it "closes again once the link is reset" do
      get event_path(event, invite: event.invite_token)
      event.reset_invite_link!

      get event_path(event)

      expect(response).to redirect_to(root_path)
    end
  end

  describe "public registration" do
    let(:form) { create(:form) }

    before do
      EventForm.create!(event: event, form: form, role: "registration")
      event.update!(public_registration_enabled: true)
    end

    it "turns away GET new without the invite" do
      get new_event_public_registration_path(event)

      expect(response).to redirect_to(root_path)
    end

    it "shows the form with the invite" do
      get new_event_public_registration_path(event, invite: event.invite_token)

      expect(response).to have_http_status(:ok)
    end

    it "rejects POST create without the invite" do
      expect {
        post event_public_registration_path(event), params: { public_registration: {} }
      }.not_to change(EventRegistration, :count)

      expect(response).to redirect_to(root_path)
    end
  end

  describe "signed-in one-click registration" do
    before { sign_in user }

    it "rejects a user without the invite" do
      expect { post event_registrant_registration_path(event_id: event.id) }.not_to change(EventRegistration, :count)

      expect(response).to redirect_to(root_path)
    end

    it "registers a user who opened the invite link" do
      get event_path(event, invite: event.invite_token)

      expect { post event_registrant_registration_path(event_id: event.id) }.to change(EventRegistration, :count).by(1)
    end
  end

  describe "PATCH reset_invite_link" do
    it "lets an admin issue a new link" do
      sign_in create(:user, :admin)
      old_token = event.invite_token

      patch reset_invite_link_event_path(event)

      expect(event.reload.invite_token).not_to eq(old_token)
      expect(response).to redirect_to(edit_event_path(event, anchor: "display_settings"))
    end

    it "is off-limits to other users" do
      sign_in user
      old_token = event.invite_token

      patch reset_invite_link_event_path(event)

      expect(event.reload.invite_token).to eq(old_token)
    end
  end

  describe "edit form" do
    it "shows the invite link to an admin" do
      sign_in create(:user, :admin)

      get edit_event_path(event)

      expect(response.body).to include(event_url(event, invite: event.invite_token))
    end
  end
end
