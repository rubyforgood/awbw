require "rails_helper"

RSpec.describe "Events::BulkInvites", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:event) { create(:event, facilitator_training: true) }
  let!(:no_account) do
    create(:event_registration, event: event,
      registrant: create(:person, :without_user, email: "newbie@example.com", first_name: "Newbie", last_name: "One"))
  end
  let!(:has_account) do
    create(:event_registration, event: event,
      registrant: create(:person, :invited, first_name: "Existing", last_name: "Two"))
  end
  let!(:welcomed) do
    create(:event_registration, event: event,
      registrant: create(:person, first_name: "Already", last_name: "Welcomed")).tap do |registration|
      create(:notification, noticeable: registration, kind: "welcome_instructions",
             notification_type: 1, recipient_role: :person,
             recipient_email: registration.registrant.preferred_email)
    end
  end
  let!(:revoked) do
    person = create(:person, first_name: "Revoked", last_name: "Person")
    AccountRoles.grant!(person.user, :basic)
    AccountRoles.end!(person.user, :basic, reason: "revoked")
    create(:event_registration, event: event, registrant: person)
  end

  before { sign_in admin }

  def checked?(body, registration)
    node = Nokogiri::HTML(body).at_css("#registration_ids_#{registration.id}")
    node.present? && node["checked"].present?
  end

  describe "the welcome picker" do
    it "lists registrants who haven't been welcomed, pre-checked" do
      get preview_reminder_event_path(event, mode: "invite")

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Send welcome emails")
      expect(response.body).to include("Newbie One")
      expect(response.body).to include("Existing Two")
      expect(response.body).not_to include("Already Welcomed")
      expect(response.body).not_to include("Revoked Person")
      expect(checked?(response.body, no_account)).to be(true)
    end

    it "links between bulk email and invite mode in both directions" do
      get preview_reminder_event_path(event)
      expect(response.body).to include(preview_reminder_event_path(event, mode: "invite"))

      get preview_reminder_event_path(event, mode: "invite")
      expect(response.body).to include("Send a bulk email")
    end

    it "previews the fixed welcome email and hides the editable subject/message" do
      get preview_reminder_event_path(event, mode: "invite")

      expect(response.body).to include("Welcome to the AWBW Portal")
      expect(response.body).to include("can't be edited")
      # No editable draft fields in invite mode.
      expect(response.body).not_to include('name="custom_message"')
      expect(response.body).not_to include('name="custom_subject"')
    end

    it "is not offered for a regular event" do
      event.update!(facilitator_training: false)

      get preview_reminder_event_path(event, mode: "invite")

      expect(response.body).not_to include("Send welcome emails")
      expect(response.body).to include("Send bulk emails")
    end
  end

  describe "confirm interstitial" do
    it "shows the welcome email without sending" do
      expect {
        post confirm_reminder_event_path(event), params: { mode: "invite", registration_ids: [ no_account.id ] }
      }.not_to change(User, :count)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Send welcome emails")
      expect(response.body).to include("Welcome to the AWBW Portal")
    end
  end

  describe "sending welcomes" do
    it "creates an account for each recipient and sends the welcome email" do
      expect {
        post send_reminder_event_path(event), params: { mode: "invite", registration_ids: [ no_account.id ] }
      }.to change { no_account.registrant.reload.user }.from(nil)
        .and have_enqueued_mail(WelcomeMailer, :training)
        .and change(PasswordlessToken, :count).by(0)

      expect(response).to redirect_to(registrants_event_path(event))
      expect(flash[:notice]).to include("Welcome emails")
    end

    it "attributes the welcome to the admin who sent it" do
      post send_reminder_event_path(event), params: { mode: "invite", registration_ids: [ no_account.id ] }

      user = no_account.registrant.reload.user
      expect(user.roles.find_by(role: "basic").created_by).to eq(admin)
    end

    it "records the welcome on the registration" do
      expect {
        post send_reminder_event_path(event), params: { mode: "invite", registration_ids: [ no_account.id ] }
      }.to change {
        Notification.where(noticeable: no_account, kind: "welcome_instructions").count
      }.by(1)
    end

    it "redirects back to the picker when nothing is selected" do
      post send_reminder_event_path(event), params: { mode: "invite", registration_ids: [] }

      expect(response).to redirect_to(preview_reminder_event_path(event, mode: "invite", custom_message: "", custom_subject: "", hide_event_card: "0", hide_ticket_button: "0"))
      expect(flash[:alert]).to be_present
    end
  end
end
