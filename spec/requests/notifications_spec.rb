require "rails_helper"

RSpec.describe "Notifications", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:regular_user) { create(:user) }
  let(:notification) { create(:notification, recipient_email: regular_user.email) }

  describe "GET /communications (friendly alias)" do
    before { sign_in admin }

    it "redirects to /notifications" do
      get "/communications"
      expect(response).to redirect_to("/notifications")
    end

    it "preserves filter params on the redirect" do
      get "/communications", params: { email: "kim" }
      expect(response).to redirect_to("/notifications?email=kim")
    end
  end

  describe "GET /notifications" do
    before { sign_in admin }

    let(:turbo_headers) { { "Turbo-Frame" => "notifications_results" } }
    let!(:story_notification) { create(:notification, noticeable: create(:story_idea), email_subject: "New story idea") }
    let!(:user_notification) { create(:notification, noticeable: create(:user), email_subject: "Welcome") }

    it "shows the email param in the Email contains box" do
      get notifications_path, params: { email: "kim.davis@gmail.com" }
      value = Nokogiri::HTML(response.body).at_css('input[name="email"]')&.[]("value")
      expect(value).to eq("kim.davis@gmail.com")
    end

    context "back eyebrow" do
      it "links to the originating record when arrived from it" do
        person = create(:person, first_name: "Umberto", last_name: "User")
        get notifications_path(return_to_type: "Person", return_to_id: person.id)

        expect(response.body).to include(edit_person_path(person))
        expect(response.body).to include("Umberto User")
      end

      it "falls back to admin home when reached directly" do
        get notifications_path
        expect(response.body).to include("Admin home")
      end

      it "ignores an unrecognized return_to_type" do
        get notifications_path(return_to_type: "User", return_to_id: user_notification.id)
        expect(response.body).to include("Admin home")
      end
    end

    it "filters by email_topic" do
      matching = create(:notification, email_subject: "Confirm your new email address")
      get notifications_path, params: { email_topic: "User: confirm new email" }, headers: turbo_headers
      expect(response.body).to include(matching.recipient_email)
      expect(response.body).not_to include(story_notification.recipient_email)
    end

    it "filters by record_type" do
      get notifications_path, params: { record_type: "StoryIdea" }, headers: turbo_headers
      expect(response.body).to include(story_notification.recipient_email)
      expect(response.body).not_to include(user_notification.recipient_email)
    end

    context "filtering by responded_status" do
      let!(:fyi_responded)     { create(:notification, kind: "contact_us_fyi", responded: true,  recipient_email: "yes-fyi@example.com") }
      let!(:fyi_not_responded) { create(:notification, kind: "contact_us_fyi", responded: false, recipient_email: "no-fyi@example.com") }
      let!(:user_confirmation) { create(:notification, kind: "contact_us",                       recipient_email: "confirm@example.com") }

      it "yes returns only responded contact_us_fyi notifications" do
        get notifications_path, params: { responded_status: "yes" }, headers: turbo_headers
        expect(response.body).to include(fyi_responded.recipient_email)
        expect(response.body).not_to include(fyi_not_responded.recipient_email)
        expect(response.body).not_to include(user_confirmation.recipient_email)
      end

      it "no returns only unresponded contact_us_fyi notifications" do
        get notifications_path, params: { responded_status: "no" }, headers: turbo_headers
        expect(response.body).to include(fyi_not_responded.recipient_email)
        expect(response.body).not_to include(fyi_responded.recipient_email)
        expect(response.body).not_to include(user_confirmation.recipient_email)
      end

      it "na excludes contact_us_fyi notifications" do
        get notifications_path, params: { responded_status: "na" }, headers: turbo_headers
        expect(response.body).to include(user_confirmation.recipient_email)
        expect(response.body).not_to include(fyi_responded.recipient_email)
        expect(response.body).not_to include(fyi_not_responded.recipient_email)
      end
    end

    context "a pending notification that has been resent" do
      it "keeps the Pending status and flags that it was resent" do
        root = create(:notification, recipient_email: "stuck@example.com")
        create(:notification, recipient_email: "stuck@example.com",
               parent_notification_id: root.id, root_notification_id: root.id)

        get notifications_path, params: { email: "stuck@example.com" }, headers: turbo_headers

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Pending")
        expect(response.body).to include("Resent 1 time")
      end
    end

    context "filtering by status" do
      let!(:delivered) { create(:notification, recipient_email: "delivered@example.com", delivered_at: Time.current) }
      let!(:pending)   { create(:notification, recipient_email: "pending@example.com") }
      let!(:failed)    { create(:notification, recipient_email: "failed@example.com", error_at: Time.current) }
      let!(:archived)  { create(:notification, recipient_email: "archived@example.com", created_at: Notification::LAUNCHED_ON - 1.day) }

      it "pending returns undelivered post-launch rows, including resent ones" do
        create(:notification, recipient_email: "pending@example.com",
               parent_notification_id: pending.id, root_notification_id: pending.id)

        get notifications_path, params: { delivery_status: "pending" }, headers: turbo_headers

        expect(response.body).to include("pending@example.com")
        expect(response.body).to include("Resent 1 time")
        expect(response.body).not_to include("delivered@example.com")
        expect(response.body).not_to include("failed@example.com")
        expect(response.body).not_to include("archived@example.com")
      end

      it "delivered returns only delivered rows" do
        get notifications_path, params: { delivery_status: "delivered" }, headers: turbo_headers

        expect(response.body).to include("delivered@example.com")
        expect(response.body).not_to include("pending@example.com")
        expect(response.body).not_to include("failed@example.com")
        expect(response.body).not_to include("archived@example.com")
      end

      it "failed returns only errored, undelivered rows" do
        get notifications_path, params: { delivery_status: "failed" }, headers: turbo_headers

        expect(response.body).to include("failed@example.com")
        expect(response.body).not_to include("pending@example.com")
        expect(response.body).not_to include("delivered@example.com")
        expect(response.body).not_to include("archived@example.com")
      end

      it "archived returns only pre-launch undelivered rows" do
        get notifications_path, params: { delivery_status: "archived" }, headers: turbo_headers

        expect(response.body).to include("archived@example.com")
        expect(response.body).not_to include("pending@example.com")
        expect(response.body).not_to include("delivered@example.com")
        expect(response.body).not_to include("failed@example.com")
      end

      it "explains the Archived status with an info tooltip" do
        get notifications_path, params: { email: "archived@example.com" }, headers: turbo_headers

        expect(response.body).to include(Notification::ARCHIVED_HELP)
      end

      it "resent returns rows in a resend chain, not unrelated statuses" do
        create(:notification, recipient_email: "pending@example.com",
               parent_notification_id: pending.id, root_notification_id: pending.id)

        get notifications_path, params: { delivery_status: "resent" }, headers: turbo_headers

        expect(response.body).to include("pending@example.com")
        expect(response.body).not_to include("delivered@example.com")
        expect(response.body).not_to include("failed@example.com")
        expect(response.body).not_to include("archived@example.com")
      end
    end

    context "resend indicator across statuses" do
      it "shows the resent indicator on a delivered row, but offers no resend button" do
        delivered_root = create(:notification, recipient_email: "delivered-resent@example.com", delivered_at: Time.current)
        create(:notification, recipient_email: "child@example.com",
               parent_notification_id: delivered_root.id, root_notification_id: delivered_root.id)

        get notifications_path, params: { email: "delivered-resent@example.com" }, headers: turbo_headers

        expect(response.body).to include("Resent 1 time")
        expect(response.body).not_to include(resend_notification_path(delivered_root))
      end
    end

    context "resend button on a pending row" do
      it "offers a resend button that breaks out of the results frame" do
        pending = create(:notification, recipient_email: "resend-me@example.com")

        get notifications_path, params: { email: "resend-me@example.com" }, headers: turbo_headers

        form = Capybara.string(response.body).find("form[action='#{resend_notification_path(pending)}']")
        expect(form["data-turbo-frame"]).to eq("_top")
      end

      it "offers a resend button on a failed row too" do
        failed = create(:notification, recipient_email: "failed-resend@example.com", error_at: Time.current)

        get notifications_path, params: { email: "failed-resend@example.com" }, headers: turbo_headers

        expect(response.body).to include("Failed")
        expect(response.body).to include(resend_notification_path(failed))
      end

      it "omits the resend button for a non-resendable Devise email" do
        devise = create(:notification, kind: "account_confirmation", recipient_email: "devise@example.com")

        get notifications_path, params: { email: "devise@example.com" }, headers: turbo_headers

        expect(response.body).to include("Pending")
        expect(response.body).not_to include(resend_notification_path(devise))
      end
    end

    it "wraps results in a turbo frame" do
      get notifications_path, headers: turbo_headers
      expect(response.body).to include('id="notifications_results"')
    end

    it "tracks a page view of the communications list (staff usage)" do
      expect(Analytics::AhoyTracker).to receive(:track_event).with(anything, "view.notifications", { page: "index" })
      get notifications_path
    end

    it "does not track a page view on the lazy turbo-frame request" do
      expect(Analytics::AhoyTracker).not_to receive(:track_event).with(anything, "view.notifications", anything)
      get notifications_path, headers: turbo_headers
    end

    it "links a form submission noticeable to its show page" do
      submission = create(:form_submission)
      create(:notification, noticeable: submission, recipient_email: "bulk-payer@example.com")

      get notifications_path, headers: turbo_headers

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("bulk-payer@example.com")
      expect(response.body).to include(form_submission_path(submission))
    end

    context "responded toggle rendering" do
      let!(:fyi)             { create(:notification, kind: "contact_us_fyi", responded: false, recipient_email: "fyi@example.com") }
      let!(:fyi_done)        { create(:notification, kind: "contact_us_fyi", responded: true,  recipient_email: "done@example.com") }
      let!(:user_confirm)    { create(:notification, kind: "contact_us",                      recipient_email: "confirm@example.com") }
      let!(:other)           { create(:notification, kind: "reset_password_fyi",              recipient_email: "other@example.com") }

      it "renders an unresponded toggle for unresponded contact_us_fyi rows" do
        get notifications_path, params: { email: "fyi@example.com" }, headers: turbo_headers

        button = Nokogiri::HTML(response.body)
          .at_css("form##{ActionView::RecordIdentifier.dom_id(fyi, :responded)} button")
        expect(button["aria-pressed"]).to eq("false")
      end

      it "renders a responded toggle for responded contact_us_fyi rows" do
        get notifications_path, params: { email: "done@example.com" }, headers: turbo_headers

        button = Nokogiri::HTML(response.body)
          .at_css("form##{ActionView::RecordIdentifier.dom_id(fyi_done, :responded)} button")
        expect(button["aria-pressed"]).to eq("true")
      end

      it "renders an em-dash placeholder (no toggle) for contact_us auto-confirmations" do
        get notifications_path, params: { email: "confirm@example.com" }, headers: turbo_headers

        expect(response.body).to include(user_confirm.recipient_email)
        expect(response.body).not_to include(ActionView::RecordIdentifier.dom_id(user_confirm, :responded))
      end

      it "renders an em-dash placeholder (no toggle) for other kinds" do
        get notifications_path, params: { email: "other@example.com" }, headers: turbo_headers

        expect(response.body).to include(other.recipient_email)
        expect(response.body).not_to include(ActionView::RecordIdentifier.dom_id(other, :responded))
      end
    end
  end

  describe "GET /notifications/new" do
    context "as an admin" do
      before { sign_in admin }

      it "renders the new communication form" do
        get new_notification_path

        expect(response).to have_http_status(:success)
        expect(response.body).to include("New communication")
        expect(response.body).to include("Search people by name or email")
      end
    end

    context "as a regular user" do
      before { sign_in regular_user }

      it "is not authorized" do
        get new_notification_path

        expect(response).to redirect_to(root_path)
      end
    end

    context "as a guest" do
      it "redirects to sign in" do
        get new_notification_path

        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  describe "POST /notifications" do
    let(:person) { create(:person, email: "logged@example.com") }
    let(:valid_params) do
      {
        person_id: person.id,
        notification: {
          channel: "phone",
          email_subject: "Called about registration",
          email_body_text: "Left a voicemail."
        }
      }
    end

    context "as an admin" do
      before { sign_in admin }

      it "logs a manual communication against the person, attributed to the sender" do
        expect {
          post notifications_path, params: valid_params
        }.to change(Notification, :count).by(1)

        notification = Notification.last
        expect(notification.noticeable).to eq(person)
        expect(notification.recipient_email).to eq(person.communications_email)
        expect(notification.sender).to eq(admin)
        expect(notification.channel).to eq("phone")
        expect(notification.email_subject).to eq("Called about registration")
        expect(notification.kind).to eq("manual_log")
        expect(response).to redirect_to(notifications_path)
      end

      it "binds the logged communication to the person even with no email on file" do
        emailless = create(:person, user: nil, email: nil, email_2: nil)

        post notifications_path, params: valid_params.merge(person_id: emailless.id)

        notification = Notification.last
        expect(notification.person).to eq(emailless)
        expect(notification.recipient_email).to eq("n/a")
      end

      it "defaults a logged communication to outgoing" do
        post notifications_path, params: valid_params
        expect(Notification.last.direction).to eq("outgoing")
      end

      it "logs an incoming communication when the direction is set" do
        post notifications_path, params: valid_params.deep_merge(notification: { direction: "incoming" })
        expect(Notification.last).to be_incoming
      end

      it "records the responded flag on an incoming communication" do
        post notifications_path, params: valid_params.deep_merge(notification: { direction: "incoming", responded: "1" })
        expect(Notification.last).to be_responded
      end

      it "re-renders with an error when no person is selected" do
        expect {
          post notifications_path, params: valid_params.except(:person_id)
        }.not_to change(Notification, :count)

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.body).to include("Select a person")
      end

      it "re-renders when the subject is blank" do
        expect {
          post notifications_path, params: valid_params.deep_merge(notification: { email_subject: "" })
        }.not_to change(Notification, :count)

        expect(response).to have_http_status(:unprocessable_content)
      end
    end

    context "as a regular user" do
      before { sign_in regular_user }

      it "is not authorized and creates nothing" do
        expect {
          post notifications_path, params: valid_params
        }.not_to change(Notification, :count)

        expect(response).to redirect_to(root_path)
      end
    end

    context "as a guest" do
      it "redirects to sign in" do
        post notifications_path, params: valid_params

        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  describe "GET /notifications/:id" do
    let(:fyi)          { create(:notification, kind: "contact_us_fyi") }
    let(:user_confirm) { create(:notification, kind: "contact_us") }
    let(:other)        { create(:notification, kind: "reset_password_fyi") }

    context "as an admin" do
      before { sign_in admin }

      it "renders the responded toggle for contact_us_fyi" do
        get notification_path(fyi)

        button = Nokogiri::HTML(response.body)
          .at_css("form##{ActionView::RecordIdentifier.dom_id(fyi, :responded)} button")
        expect(button["aria-pressed"]).to eq("false")
      end

      it "renders the responded toggle for an incoming communication" do
        incoming = create(:notification, :incoming, kind: "reset_password_fyi")
        get notification_path(incoming)

        expect(response.body).to include(ActionView::RecordIdentifier.dom_id(incoming, :responded))
      end

      it "tracks the view so staff usage of communications is measurable" do
        expect(Analytics::AhoyTracker).to receive(:track).with(anything, :view, fyi)
        get notification_path(fyi)
      end

      it "does not render the responded toggle for contact_us (auto-confirmation)" do
        get notification_path(user_confirm)

        expect(response.body).not_to include(ActionView::RecordIdentifier.dom_id(user_confirm, :responded))
      end

      it "does not render the responded toggle for other kinds" do
        get notification_path(other)

        expect(response.body).not_to include(ActionView::RecordIdentifier.dom_id(other, :responded))
      end

      # Scoped to the From row's <dd> so an unrelated mention of the sender or of
      # "AWBW Portal" elsewhere on the page can't satisfy (or break) the assertion.
      def from_row(body)
        Capybara.string(body).find(:xpath, "//dt[normalize-space()='From']/following-sibling::dd[1]")
      end

      def to_row(body)
        Capybara.string(body).find(:xpath, "//dt[normalize-space()='To']/following-sibling::dd[1]")
      end

      it "names the sending person in the From row when a sender is set" do
        sender = create(:user, :admin, first_name: "Dana", last_name: "Sender")
        sent = create(:notification, kind: "event_registration_reminder", sender: sender)

        get notification_path(sent)

        expect(from_row(response.body)).to have_text("Dana Sender")
      end

      it "shows AWBW Portal in the From row for automated messages with no sender" do
        automated = create(:notification, kind: "account_confirmation", sender: nil)

        get notification_path(automated)

        expect(from_row(response.body)).to have_text("AWBW Portal")
      end

      it "flips From/To for an incoming communication — the person sent it to the author" do
        author = create(:user, :admin, first_name: "Dana", last_name: "Sender")
        incoming = create(:notification, :incoming, kind: "manual_log", channel: "phone",
                          email_subject: "They called us", sender: author, recipient_email: "kim@example.com")

        get notification_path(incoming)

        expect(from_row(response.body)).to have_text("kim@example.com")
        expect(to_row(response.body)).to have_text("Dana Sender")
      end

      it "renders an edit-button link to a known contact on the To side" do
        contact = create(:person, email: "kim@example.com")
        sent = create(:notification, kind: "event_registration_reminder", recipient_email: "kim@example.com")

        get notification_path(sent)

        expect(to_row(response.body)).to have_link(href: edit_person_path(contact))
      end

      it "renders a noticeable person as an edit button linking to their edit page" do
        person = create(:person)
        about = create(:notification, noticeable: person)

        get notification_path(about)

        noticeable_row = Capybara.string(response.body).find(:xpath, "//dt[normalize-space()='Noticeable']/following-sibling::dd[1]")
        expect(noticeable_row).to have_link(href: edit_person_path(person))
      end
    end

    context "as a non-admin owner" do
      let(:fyi) { create(:notification, kind: "contact_us_fyi", recipient_email: regular_user.email) }

      before { sign_in regular_user }

      it "does not render the responded toggle even on contact_us_fyi" do
        get notification_path(fyi)

        expect(response.body).not_to include(ActionView::RecordIdentifier.dom_id(fyi, :responded))
      end
    end
  end

  describe "PATCH /notifications/:id" do
    let(:contact_notification) { create(:notification, kind: "contact_us_fyi", recipient_email: regular_user.email) }

    context "as an admin" do
      before { sign_in admin }

      it "marks the notification as responded" do
        patch notification_path(contact_notification), params: { notification: { responded: "1" } },
              headers: { "Accept" => "text/vnd.turbo-stream.html" }

        expect(response).to have_http_status(:ok)
        expect(contact_notification.reload.responded).to be(true)
      end

      it "marks the notification as not responded" do
        contact_notification.update!(responded: true)

        patch notification_path(contact_notification), params: { notification: { responded: "0" } },
              headers: { "Accept" => "text/vnd.turbo-stream.html" }

        expect(response).to have_http_status(:ok)
        expect(contact_notification.reload.responded).to be(false)
      end

      it "replaces the responded toggle and shows Saved" do
        patch notification_path(contact_notification),
              params: { toggle: "responded", notification: { responded: "1" } },
              headers: { "Accept" => "text/vnd.turbo-stream.html" }

        expect(response).to have_http_status(:ok)
        expect(contact_notification.reload.responded).to be(true)
        expect(response.body).to include(ActionView::RecordIdentifier.dom_id(contact_notification, :responded), "Saved")
      end

      it "tracks a responded change as an ahoy event" do
        expect(Analytics::AhoyTracker).to receive(:track_event)
          .with(anything, "update.notification.responded", hash_including(resource_id: contact_notification.id, responded: true))

        patch notification_path(contact_notification), params: { notification: { responded: "1" } }
      end

      it "does not track when the update leaves responded unchanged" do
        expect(Analytics::AhoyTracker).not_to receive(:track_event)

        patch notification_path(contact_notification), params: { notification: { channel: "email" } }
      end

      context "editing the body of an incoming communication" do
        let(:incoming) { create(:notification, :incoming, kind: "manual_log", channel: "phone", email_subject: "They called", email_body_text: "Original note") }

        it "tracks a body change as an ahoy event" do
          expect(Analytics::AhoyTracker).to receive(:track_event)
            .with(anything, "update.notification.body", hash_including(resource_id: incoming.id))

          patch notification_path(incoming), params: { notification: { email_body_text: "Updated note" } }
        end

        it "does not track when the body is unchanged" do
          expect(Analytics::AhoyTracker).not_to receive(:track_event)
            .with(anything, "update.notification.body", anything)

          patch notification_path(incoming), params: { notification: { email_body_text: "Original note" } }
        end
      end

      it "does not track a body change on an outgoing communication" do
        outgoing = create(:notification, email_body_text: "Original")

        expect(Analytics::AhoyTracker).not_to receive(:track_event)
          .with(anything, "update.notification.body", anything)

        patch notification_path(outgoing), params: { notification: { email_body_text: "Changed" } }
      end

      context "flagging for follow-up" do
        let(:turbo_headers) { { "Accept" => "text/vnd.turbo-stream.html" } }

        it "raises the flag and re-renders the toggle as flagged" do
          patch notification_path(contact_notification), params: { toggle: "flagged", notification: { flagged: "1" } }, headers: turbo_headers

          expect(response).to have_http_status(:ok)
          expect(contact_notification.reload).to be_flagged
          expect(response.body).to include("flag_notification_#{contact_notification.id}")
          expect(response.body).to include("text-orange-500", "Saved")
        end

        it "clears the flag" do
          contact_notification.update!(flagged: true)

          patch notification_path(contact_notification), params: { toggle: "flagged", notification: { flagged: "0" } }, headers: turbo_headers

          expect(response).to have_http_status(:ok)
          expect(contact_notification.reload).not_to be_flagged
        end
      end

      context "saving an inline edit on a person's combined feed" do
        let(:turbo_headers) { { "Accept" => "text/vnd.turbo-stream.html" } }
        let(:person) { create(:person, email: "primary@example.com") }
        let(:logged) do
          create(:notification, noticeable: person, recipient_email: "primary@example.com", email_subject: "Phone call",
                                kind: "manual_log", channel: "phone", recipient_role: "person", notification_type: 0)
        end

        it "keeps the re-rendered row's date link scoped to that person" do
          patch notification_path(logged),
                params: { combined: 1, for_person_id: person.id, notification: { email_subject: "Phone call again" } },
                headers: turbo_headers

          expect(response).to have_http_status(:ok)
          expect(CGI.unescapeHTML(response.body))
            .to include(comments_and_communications_path(person_id: person.id, notification_id: logged.id))
        end
      end
    end

    context "as a regular user" do
      before { sign_in regular_user }

      it "does not allow updating" do
        patch notification_path(contact_notification), params: { notification: { responded: "1" } }

        expect(contact_notification.reload.responded).to be(false)
        expect(response).to redirect_to(root_path)
      end
    end

    context "as a guest" do
      it "redirects to sign in" do
        patch notification_path(contact_notification), params: { notification: { responded: "1" } }

        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  describe "POST /notifications/:id/resend" do
    context "as an admin" do
      before { sign_in admin }

      it "creates a new notification with parent and root notification IDs" do
        # Force creation of the notification before the expect block
        notification_id = notification.id

        # Perform the action with jobs inline
        perform_enqueued_jobs do
          expect {
            post resend_notification_path(notification_id)
          }.to change(Notification, :count).by(1)
        end

        new_notification = Notification.last
        expect(new_notification.parent_notification_id).to eq(notification.id)
        expect(new_notification.root_notification_id).to eq(notification.id)
        expect(new_notification.kind).to eq(notification.kind)
        expect(new_notification.recipient_email).to eq(notification.recipient_email)
      end

      it "attributes the resent copy to the admin who resent it" do
        post resend_notification_path(notification.id)

        expect(Notification.last.sender).to eq(admin)
      end

      # A resend is meant to put the same email back in the inbox, so everything
      # that shaped the original body and subject has to travel with it.
      context "with a composed bulk reminder" do
        let(:reminder) do
          create(:notification, :bulk,
                 kind: "event_registration_reminder",
                 noticeable: create(:event_registration),
                 recipient_role: :person,
                 custom_message: "See you tomorrow!",
                 custom_subject: "Reminder: see you tomorrow",
                 hide_event_card: true,
                 hide_ticket_button: true,
                 hide_ce_deadlines: true)
        end

        it "carries the composed message, subject, and hide choices onto the resent copy" do
          post resend_notification_path(reminder)

          resent = Notification.last
          expect(resent.custom_message).to eq("See you tomorrow!")
          expect(resent.custom_subject).to eq("Reminder: see you tomorrow")
          expect(resent.hide_event_card).to be(true)
          expect(resent.hide_ticket_button).to be(true)
          expect(resent.hide_ce_deadlines).to be(true)
        end

        it "carries the linked callout and resource onto the resent copy" do
          callout = create(:registration_ticket_callout, event: reminder.noticeable.event)
          resource = create(:resource)
          reminder.update!(linked_callout: callout, linked_resource: resource)

          post resend_notification_path(reminder)

          resent = Notification.last
          expect(resent.linked_callout).to eq(callout)
          expect(resent.linked_resource).to eq(resource)
        end

        it "delivers the same email the registrant originally received" do
          perform_enqueued_jobs { post resend_notification_path(reminder) }

          mail = ActionMailer::Base.deliveries.last
          expect(mail.subject).to eq("Reminder: see you tomorrow")
          expect(mail.html_part.body.encoded).to include("See you tomorrow!")
          # #166534 is the event-details card's green title colour — hidden here.
          expect(mail.html_part.body.encoded).not_to include("#166534")
        end

        # The copy is a fresh, individually-triggered send, so it isn't part of
        # the original batch and shouldn't wear the "Bulk" pill.
        it "does not mark the resent copy as bulk" do
          post resend_notification_path(reminder)

          expect(Notification.last).not_to be_bulk
        end
      end

      it "tracks resend chain correctly when resending a resent notification" do
        # Create first resend
        first_resend = nil
        perform_enqueued_jobs do
          post resend_notification_path(notification)
          first_resend = Notification.last
        end

        # Resend the resend
        perform_enqueued_jobs do
          expect {
            post resend_notification_path(first_resend)
          }.to change(Notification, :count).by(1)
        end

        second_resend = Notification.last
        expect(second_resend.parent_notification_id).to eq(first_resend.id)
        expect(second_resend.root_notification_id).to eq(notification.id)
      end

      it "calculates resend count correctly" do
        notification_id = notification.id

        # Create two resends
        perform_enqueued_jobs do
          post resend_notification_path(notification_id)
          post resend_notification_path(notification_id)
        end

        notification.reload
        expect(notification.resend_count).to eq(2)
      end

      it "sends the notification email" do
        perform_enqueued_jobs do
          expect {
            post resend_notification_path(notification)
          }.to change { ActionMailer::Base.deliveries.count }.by(1)
        end
      end

      it "updates the new notification with delivery details" do
        perform_enqueued_jobs do
          post resend_notification_path(notification)
        end

        new_notification = Notification.last
        expect(new_notification.delivered_at).to be_present
        expect(new_notification.email_subject).to be_present
      end

      it "redirects to the original notification with success message" do
        post resend_notification_path(notification)

        expect(response).to redirect_to(notification_path(notification))
        follow_redirect!
        expect(response.body).to include("Communication has been resent successfully")
      end

      it "denies resending Devise-originated notifications" do
        devise_notification = create(:notification, kind: "account_confirmation", recipient_email: regular_user.email)

        expect {
          post resend_notification_path(devise_notification)
        }.not_to change(Notification, :count)

        expect(response).to redirect_to(root_path)
      end
    end

    context "as a regular user" do
      before { sign_in regular_user }

      it "does not allow resending" do
        # Force creation of the notification before the expect block
        notification_id = notification.id

        expect {
          post resend_notification_path(notification_id)
        }.not_to change(Notification, :count)

        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to be_present
      end
    end

    context "as a guest" do
      it "redirects to new user session path" do
        post resend_notification_path(notification)

        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end
end
