require "rails_helper"

RSpec.describe NotificationMailer, type: :mailer do
  describe "submission times in the recipient's time zone" do
    let(:submitted_at) { Time.utc(2026, 8, 12, 18) }
    let(:eastern_user) { create(:user, :with_person, time_zone: "Eastern Time (US & Canada)") }

    def notification_for(kind, noticeable, person)
      create(:notification, kind: kind, noticeable: noticeable, person: person,
             recipient_role: "person", recipient_email: person.email.presence || "someone@example.com")
    end

    it "uses the recipient's time zone for an idea" do
      idea = create(:story_idea, created_by: eastern_user, created_at: submitted_at)
      mail = described_class.idea_submitted(notification_for("idea_submitted", idea, eastern_user.person))

      expect(mail.text_part.body.decoded).to include("August 12, 2026 at 2:00 PM EDT")
    end

    it "uses the recipient's time zone for a workshop log" do
      log = create(:workshop_log, created_by: eastern_user, created_at: submitted_at)
      mail = described_class.workshop_log_submitted(notification_for("workshop_log_submitted", log, eastern_user.person))

      expect(mail.text_part.body.decoded).to include("August 12, 2026 at 2:00 PM EDT")
    end

    it "uses the recipient's time zone for a form submission" do
      submission = FormSubmission.create!(form: create(:form), person: eastern_user.person, role: "public", created_at: submitted_at)
      mail = described_class.form_submission_confirmation(notification_for("form_submission_confirmation", submission, eastern_user.person))

      expect(mail.html_part.body.decoded).to include("August 12, 2026 at 2:00 PM EDT")
    end

    it "falls back to Pacific when the recipient has no account" do
      person = create(:person, email: "no-account@example.com")
      submission = FormSubmission.create!(form: create(:form), person: person, role: "public", created_at: submitted_at)
      mail = described_class.form_submission_confirmation(notification_for("form_submission_confirmation", submission, person))

      expect(mail.text_part.body.decoded).to include("August 12, 2026 at 11:00 AM PDT")
    end
  end

  describe "#account_email_changed" do
    let(:user) { create(:user, :with_person, email: "new@example.com") }

    it "tells the new address its login email changed" do
      notification = create(:notification, kind: "account_email_changed", noticeable: user,
                            recipient_role: "person", recipient_email: "new@example.com")
      mail = described_class.account_email_changed(notification)

      expect(mail.to).to eq([ "new@example.com" ])
      expect(mail.subject).to eq(NotificationMailer::ACCOUNT_EMAIL_CHANGED_SUBJECT)
      expect(mail.html_part.body.decoded).to include("is now <strong>new@example.com</strong>")
      expect(mail.text_part.body.decoded).not_to include("previous address")
    end

    it "explains the notice when it goes to the previous address" do
      notification = create(:notification, kind: "account_email_changed", noticeable: user,
                            recipient_role: "person", recipient_email: "old@example.com")
      mail = described_class.account_email_changed(notification)

      expect(mail.to).to eq([ "old@example.com" ])
      expect(mail.text_part.body.decoded).to include("is now new@example.com")
      expect(mail.text_part.body.decoded).to include("sending this to your previous address")
    end
  end

  describe "#profile_change_reviewed" do
    let(:requester) { create(:user, :with_person, first_name: "Amy") }
    let(:request) do
      create(:profile_change_request, :secondary_email, person: requester.person, requested_by: requester,
             requested_value: "amy.work@example.com", status: "declined", reviewer_note: "Please send proof")
    end
    let(:notification) do
      create(:notification, kind: "profile_change_reviewed", noticeable: request,
             recipient_role: "person", recipient_email: "requester@example.com")
    end

    it "greets the requester, names the outcome and change, and includes the staff note" do
      mail = described_class.profile_change_reviewed(notification)
      html = mail.html_part.body.decoded

      expect(mail.subject).to eq(NotificationMailer::PROFILE_CHANGE_REVIEWED_SUBJECT)
      expect(html).to include("Dear #{requester.person.first_name},")
      expect(html).to include("We've <strong>declined</strong> your request to change your secondary email to amy.work@example.com")
      expect(html).to include("Please send proof")
      expect(mail.text_part.body.decoded).to include("We've declined your request to change your secondary email")
      expect(mail.text_part.body.decoded).to include("Thank you,\nAWBW Staff")
    end

    it "tells a primary-email requester to sign in from the new address when approved" do
      approved = create(:profile_change_request, :primary_email, person: requester.person,
                        requested_by: requester, requested_value: "new@example.com",
                        status: "resolved", resolution_method: "approved")
      approved_notification = create(:notification, kind: "profile_change_reviewed", noticeable: approved,
                                      recipient_role: "person", recipient_email: "new@example.com")

      mail = described_class.profile_change_reviewed(approved_notification)

      html = mail.html_part.body.decoded
      expect(html).to include("Your login email is now <strong>new@example.com</strong>")
      expect(html).to include("Sign in from that address to confirm it")
      expect(html).not_to include("confirmation link")
    end
  end

  describe "#bulk_payment_confirmation_fyi" do
    let(:event) { create(:event) }
    let(:form) do
      f = FormBuilderService.new(name: "Bulk Payment", sections: %i[bulk_payment], role: "bulk_payment").call
      event.event_forms.create!(form: f, role: "bulk_payment")
      f
    end
    let(:person) { create(:person, first_name: "Pat", last_name: "Payer", email: "pat@example.com") }
    let(:submission) do
      s = FormSubmission.create!(form: form, person: person, event: event, role: "bulk_payment")
      s.form_answers.create!(form_field: form.form_fields.find_by(field_identifier: "number_of_attendees"), submitted_answer: "4")
      s
    end
    let(:notification) { create(:notification, kind: "bulk_payment_confirmation_fyi", noticeable: submission) }

    it "renders without raising" do
      expect { described_class.bulk_payment_confirmation_fyi(notification).deliver_now }.not_to raise_error
    end

    it "names the payer in the subject" do
      expect(described_class.bulk_payment_confirmation_fyi(notification).subject).to include("Pat Payer")
    end
  end

  describe "#form_link_request" do
    let(:person) { create(:person, first_name: "Fay", last_name: "Facilitator", email: "fay@example.com") }
    let(:sender) { create(:user, :admin) }
    let(:notification) do
      create(:notification, kind: "form_link_request", noticeable: person,
             recipient_role: "person", recipient_email: "fay@example.com",
             custom_subject: "Collaboration agreement (job change)",
             custom_message: "http://example.com/f/collab-job-change", sender: sender)
    end

    it "names the form and sends the public link to the person" do
      mail = described_class.form_link_request(notification)

      expect(mail.to).to eq([ "fay@example.com" ])
      expect(mail.subject).to include("Link to complete Collaboration agreement (job change)")
      expect(mail.body.encoded).to include("the Collaboration agreement (job change) to complete")
      expect(mail.body.encoded).to include("http://example.com/f/collab-job-change")
      expect(mail.body.encoded).to include("Hello Fay,")
    end
  end

  describe "#event_registration_confirmation_fyi" do
    let(:notification) { create(:notification, kind: "event_registration_confirmation_fyi", noticeable: event_registration) }

    context "when a scholarship was not requested" do
      let(:event_registration) { create(:event_registration, scholarship_requested: false) }

      it "labels the subject as a plain event registration" do
        subject = described_class.event_registration_confirmation_fyi(notification).subject
        expect(subject).to include("New event registration by")
        expect(subject).not_to include("scholarship")
      end
    end

    context "when a scholarship was requested" do
      let(:event_registration) { create(:event_registration, scholarship_requested: true) }

      it "labels the subject as an event scholarship registration" do
        subject = described_class.event_registration_confirmation_fyi(notification).subject
        expect(subject).to include("New event scholarship registration by")
      end
    end

    context "for a virtual event" do
      let(:event) { create(:event, videoconference_url: "https://zoom.us/j/123", videoconference_label: "Zoom", videoconference_passcode: "secret123") }
      let(:event_registration) { create(:event_registration, event: event) }

      it "shows the platform label as plain text" do
        body = described_class.event_registration_confirmation_fyi(notification).body.encoded
        expect(body).to include("Zoom")
      end

      it "does not include the join link, meeting ID, or passcode" do
        body = described_class.event_registration_confirmation_fyi(notification).body.encoded
        expect(body).not_to include("https://zoom.us/j/123")
        expect(body).not_to include("secret123")
        expect(body).not_to include("Meeting ID")
      end
    end
  end

  describe "#event_registration_duplicate_fyi" do
    let(:event_registration) { create(:event_registration, scholarship_requested: false) }
    let(:custom_message) { nil }
    let(:notification) do
      create(:notification, kind: "event_registration_duplicate_fyi", noticeable: event_registration,
                            custom_message: custom_message)
    end
    let(:mail) { described_class.event_registration_duplicate_fyi(notification) }

    it "flags the subject and body as a duplicate" do
      expect(mail.subject).to include("[FYI] DUPLICATE event registration by")
      expect(mail.html_part.body.decoded).to include("DUPLICATE event registration")
      expect(mail.text_part.body.decoded).to include("DUPLICATE event registration")
    end

    it "leaves out the changes box when the resubmission changed nothing" do
      expect(mail.subject).not_to include("(")
      expect(mail.html_part.body.decoded).not_to include("This submission changed the registration")
    end

    context "when the resubmission newly requested a scholarship" do
      let(:event_registration) { create(:event_registration, scholarship_requested: true) }
      let(:custom_message) { "Scholarship now requested\nW-9 now requested" }

      it "calls out the scholarship in the subject and lists every change in the body" do
        expect(mail.subject).to include("DUPLICATE event scholarship registration by")
        expect(mail.subject).to end_with("(scholarship now requested)")
        [ mail.html_part, mail.text_part ].each do |part|
          expect(part.body.decoded).to include("This submission changed the registration")
          expect(part.body.decoded).to include("Scholarship now requested")
          expect(part.body.decoded).to include("W-9 now requested")
        end
      end
    end

    context "when the resubmission changed something other than the scholarship" do
      let(:custom_message) { "Invoice now requested" }

      it "flags the subject generically" do
        expect(mail.subject).to end_with("(registration changed)")
      end
    end
  end

  describe "#idea_submitted" do
    let(:co_author) { create(:person, first_name: "Rosa") }
    let(:story_idea) { create(:story_idea, co_author: co_author, author: create(:person)) }
    let(:notification) do
      create(:notification, kind: "idea_submitted", noticeable: story_idea, person: co_author,
             recipient_role: "person", recipient_email: co_author.preferred_email)
    end

    it "greets the author it was sent to" do
      expect(described_class.idea_submitted(notification).body.encoded).to include("Hello <strong>Rosa</strong>")
    end
  end

  describe "#idea_submitted_fyi" do
    let(:user) { create(:user) }

    context "with a story_idea as noticeable" do
      let(:story_idea) { create(:story_idea, created_by: user) }
      let(:notification) { create(:notification, kind: "idea_submitted_fyi", noticeable: story_idea) }

      it "renders without raising" do
        expect {
          described_class.idea_submitted_fyi(notification).deliver_now
        }.not_to raise_error
      end

      context "without a workshop or external title" do
        let(:story_idea) { create(:story_idea, created_by: user, workshop: nil, external_workshop_title: nil) }

        it "renders without raising" do
          expect {
            described_class.idea_submitted_fyi(notification).deliver_now
          }.not_to raise_error
        end
      end

      context "with attachments" do
        let(:primary_asset) { create(:primary_asset, :with_file, owner: story_idea) }
        let(:gallery_asset) { create(:gallery_asset, :with_file, owner: story_idea) }

        before do
          primary_asset
          gallery_asset
        end

        it "includes attachments in the email body" do
          mail = described_class.idea_submitted_fyi(notification)
          expect(mail.body.encoded).to include("Attachments")
          expect(mail.body.encoded).to include(primary_asset.file.filename.to_s)
          expect(mail.body.encoded).to include(gallery_asset.file.filename.to_s)
        end

        it "renders without raising" do
          expect {
            described_class.idea_submitted_fyi(notification).deliver_now
          }.not_to raise_error
        end
      end

      context "without attachments" do
        it "does not include Attachments section" do
          mail = described_class.idea_submitted_fyi(notification)
          expect(mail.body.encoded).not_to include("Attachments")
        end
      end
    end

    context "with a workshop_idea as noticeable" do
      let(:workshop_idea) { create(:workshop_idea, created_by: user, updated_by: user) }
      let(:notification) { create(:notification, kind: "idea_submitted_fyi", noticeable: workshop_idea) }

      it "renders without raising" do
        expect {
          described_class.idea_submitted_fyi(notification).deliver_now
        }.not_to raise_error
      end
    end

    context "with a workshop_variation_idea as noticeable" do
      let(:workshop_variation_idea) { create(:workshop_variation_idea, created_by: user, updated_by: user) }
      let(:notification) { create(:notification, kind: "idea_submitted_fyi", noticeable: workshop_variation_idea) }

      it "renders without raising" do
        expect {
          described_class.idea_submitted_fyi(notification).deliver_now
        }.not_to raise_error
      end
    end
  end

  describe "#workshop_log_submitted_fyi" do
    context "with a workshop" do
      let(:workshop_log) { create(:workshop_log) }
      let(:notification) { create(:notification, kind: "workshop_log_submitted_fyi", noticeable: workshop_log) }

      it "renders without raising" do
        expect {
          described_class.workshop_log_submitted_fyi(notification).deliver_now
        }.not_to raise_error
      end

      it "includes the workshop title" do
        mail = described_class.workshop_log_submitted_fyi(notification)
        expect(mail.body.encoded).to include(workshop_log.workshop.title)
      end
    end

    context "without a workshop (external title only)" do
      let(:workshop_log) do
        create(:workshop_log, workshop: nil, external_workshop_title: "Community Art Session")
      end
      let(:notification) { create(:notification, kind: "workshop_log_submitted_fyi", noticeable: workshop_log) }

      it "renders without raising" do
        expect {
          described_class.workshop_log_submitted_fyi(notification).deliver_now
        }.not_to raise_error
      end

      it "includes the external title" do
        mail = described_class.workshop_log_submitted_fyi(notification)
        expect(mail.body.encoded).to include("Community Art Session")
      end
    end
  end

  describe "#idea_submitted" do
    let(:user) { create(:user) }
    let(:story_idea) { create(:story_idea, created_by: user) }
    let(:notification) do
      create(:notification, kind: "idea_submitted", noticeable: story_idea,
             recipient_role: "person", recipient_email: user.email)
    end

    it "renders without raising" do
      expect {
        described_class.idea_submitted(notification).deliver_now
      }.not_to raise_error
    end

    it "sends to the submitter" do
      mail = described_class.idea_submitted(notification)
      expect(mail.to).to eq([ user.email ])
    end

    it "includes a confirmation message" do
      mail = described_class.idea_submitted(notification)
      expect(mail.body.encoded).to include("Submission received")
      expect(mail.body.encoded).to include("Thank you for your submission")
    end

    context "without a workshop or external title" do
      let(:story_idea) { create(:story_idea, created_by: user, workshop: nil, external_workshop_title: nil) }

      it "renders without raising" do
        expect {
          described_class.idea_submitted(notification).deliver_now
        }.not_to raise_error
      end
    end
  end

  describe "#workshop_log_submitted" do
    let(:user) { create(:user) }

    context "with a workshop" do
      let(:workshop_log) { create(:workshop_log, created_by: user) }
      let(:notification) do
        create(:notification, kind: "workshop_log_submitted", noticeable: workshop_log,
               recipient_role: "person", recipient_email: user.email)
      end

      it "renders without raising" do
        expect {
          described_class.workshop_log_submitted(notification).deliver_now
        }.not_to raise_error
      end

      it "sends to the submitter" do
        mail = described_class.workshop_log_submitted(notification)
        expect(mail.to).to eq([ user.email ])
      end

      it "includes the workshop title" do
        mail = described_class.workshop_log_submitted(notification)
        expect(mail.body.encoded).to include(workshop_log.workshop.title)
      end
    end

    context "without a workshop (external title only)" do
      let(:workshop_log) do
        create(:workshop_log, created_by: user, workshop: nil,
               external_workshop_title: "Community Art Session")
      end
      let(:notification) do
        create(:notification, kind: "workshop_log_submitted", noticeable: workshop_log,
               recipient_role: "person", recipient_email: user.email)
      end

      it "renders without raising" do
        expect {
          described_class.workshop_log_submitted(notification).deliver_now
        }.not_to raise_error
      end

      it "includes the external title" do
        mail = described_class.workshop_log_submitted(notification)
        expect(mail.body.encoded).to include("Community Art Session")
      end
    end
  end

  describe "#story_promoted" do
    let(:submitter) { create(:user, email: "submitter@example.com") }
    let(:story_idea) { create(:story_idea, created_by: submitter) }
    let(:story) { create(:story, :published, story_idea: story_idea, title: "A Healing Story") }
    let(:notification) do
      create(:notification, kind: "story_promoted", noticeable: story, person: submitter.person,
             recipient_role: "person", recipient_email: submitter.email)
    end

    it "renders without raising" do
      expect { described_class.story_promoted(notification).deliver_now }.not_to raise_error
    end

    it "sends to the idea's submitter" do
      expect(described_class.story_promoted(notification).to).to eq([ submitter.email ])
    end

    it "announces the story is live on Story Share in the subject" do
      expect(described_class.story_promoted(notification).subject).to eq("AWBW Portal: Your story is live on Story Share")
    end

    it "names the story and greets the submitter by first name" do
      body = described_class.story_promoted(notification).body.encoded
      expect(body).to include("A Healing Story")
      expect(body).to include("Hello #{submitter.first_name_or_email}")
      expect(body).to include("now live on Story Share")
    end

    it "links to the story on Story Share when it is published" do
      body = described_class.story_promoted(notification).body.encoded
      expect(body).to include("View story")
      expect(body).to include(story_share_url(story))
      expect(body).not_to include(story_url(story))
    end

    context "when the story was created directly for an author" do
      let(:author) { create(:person, first_name: "Rosa") }
      let(:story) { create(:story, :published, author: author, title: "A Healing Story") }
      let(:notification) do
        create(:notification, kind: "story_promoted", noticeable: story, person: author,
               recipient_role: "person", recipient_email: author.preferred_email)
      end

      it "greets the author by first name" do
        expect(described_class.story_promoted(notification).body.encoded).to include("Hello <strong>Rosa</strong>")
      end
    end

    context "when the story is neither published nor publicly visible" do
      let(:story) { create(:story, :unpublished, story_idea: story_idea, title: "A Healing Story", publicly_visible: false) }

      it "omits the story link" do
        expect(described_class.story_promoted(notification).body.encoded).not_to include("View story")
      end
    end
  end

  describe "#story_shared_with_funder" do
    let(:author) { create(:person, first_name: "Rosa") }
    let(:story) { create(:story, :published, :funder_only, author: author, title: "A Healing Story") }
    let(:notification) do
      create(:notification, kind: "story_shared_with_funder", noticeable: story, person: author,
             recipient_role: "person", recipient_email: author.preferred_email)
    end
    let(:mail) { described_class.story_shared_with_funder(notification) }

    it "renders without raising" do
      expect { mail.deliver_now }.not_to raise_error
    end

    it "sends to the author" do
      expect(mail.to).to eq([ author.preferred_email ])
    end

    it "says the story was shared with the funder" do
      expect(mail.subject).to eq("AWBW Portal: Your story has been shared with the funder")
    end

    it "names the story, greets the author, and makes no Story Share promise" do
      body = mail.body.encoded
      expect(body).to include("A Healing Story")
      expect(body).to include("Hello <strong>Rosa</strong>")
      expect(body).to include("shared with the funder")
      expect(body).not_to include("live on Story Share")
    end

    it "links to the story's portal page, not Story Share" do
      body = mail.body.encoded
      expect(body).to include("View your story")
      expect(body).to include(story_url(story))
      expect(body).not_to include(story_share_url(story))
    end
  end

  describe "#story_promoted_fyi" do
    let(:submitter) { create(:user) }
    let(:story_idea) { create(:story_idea, created_by: submitter) }
    let(:story) { create(:story, story_idea: story_idea, title: "A Healing Story") }
    let(:notification) do
      create(:notification, kind: "story_promoted_fyi", noticeable: story,
             recipient_role: "admin",
             recipient_email: EmailConfigHelpers::PROGRAMS_EMAIL)
    end

    it "renders without raising" do
      expect { described_class.story_promoted_fyi(notification).deliver_now }.not_to raise_error
    end

    it "goes to the admin mailbox" do
      expect(described_class.story_promoted_fyi(notification).to).to eq([ EmailConfigHelpers::PROGRAMS_EMAIL ])
    end

    it "names the published story in the subject" do
      expect(described_class.story_promoted_fyi(notification).subject).to eq("#{described_class::FYI_PREFIX} Story published: A Healing Story")
    end

    it "credits the idea's submitter and links the original idea" do
      body = described_class.story_promoted_fyi(notification).body.encoded
      expect(body).to include("Story published")
      expect(body).to include("Idea submitted by #{submitter.full_name}")
      expect(body).to include("View original idea")
    end

    context "when the story was created directly" do
      let(:story) { create(:story, title: "A Healing Story") }

      it "leaves out the idea details" do
        body = described_class.story_promoted_fyi(notification).body.encoded
        expect(body).to include("Story published")
        expect(body).not_to include("Idea submitted by")
        expect(body).not_to include("View original idea")
      end
    end
  end

  describe "#workshop_promoted" do
    let(:author) { create(:person, first_name: "Rosa") }
    let(:workshop) { create(:workshop, :published, title: "Collage of Calm", author: author, workshop_idea: create(:workshop_idea)) }
    let(:notification) do
      create(:notification, kind: "workshop_promoted", noticeable: workshop, person: author,
             recipient_role: "person", recipient_email: author.preferred_email)
    end
    let(:mail) { described_class.workshop_promoted(notification) }

    it "tells the author their idea is published and links the workshop" do
      expect { mail.deliver_now }.not_to raise_error
      expect(mail.to).to eq([ author.preferred_email ])
      expect(mail.subject).to eq("AWBW Portal: Your workshop idea has been published")
      expect(mail.body.encoded).to include("Hello <strong>Rosa</strong>", "Collage of Calm", workshop_url(workshop))
    end
  end

  describe "#workshop_promoted_fyi" do
    let(:submitter) { create(:user) }
    let(:workshop) { create(:workshop, title: "Collage of Calm", workshop_idea: create(:workshop_idea, created_by: submitter)) }
    let(:notification) do
      create(:notification, kind: "workshop_promoted_fyi", noticeable: workshop,
             recipient_role: "admin", recipient_email: EmailConfigHelpers::PROGRAMS_EMAIL)
    end
    let(:mail) { described_class.workshop_promoted_fyi(notification) }

    it "names the workshop and submitter and links the original idea" do
      expect { mail.deliver_now }.not_to raise_error
      expect(mail.to).to eq([ EmailConfigHelpers::PROGRAMS_EMAIL ])
      expect(mail.subject).to eq("#{described_class::FYI_PREFIX} Workshop idea published: Collage of Calm")
      expect(mail.body.encoded).to include("Idea submitted by #{submitter.full_name}", "View original idea")
    end
  end

  describe "#workshop_variation_promoted" do
    let(:author) { create(:person, first_name: "Rosa") }
    let(:workshop) { create(:workshop, :published, title: "Collage of Calm") }
    let(:variation) do
      create(:workshop_variation, :published, name: "Collage with Fabric", workshop: workshop, author: author,
             workshop_variation_idea: create(:workshop_variation_idea))
    end
    let(:notification) do
      create(:notification, kind: "workshop_variation_promoted", noticeable: variation, person: author,
             recipient_role: "person", recipient_email: author.preferred_email)
    end
    let(:mail) { described_class.workshop_variation_promoted(notification) }

    it "tells the author their idea is published, naming its workshop and linking the variation" do
      expect { mail.deliver_now }.not_to raise_error
      expect(mail.to).to eq([ author.preferred_email ])
      expect(mail.subject).to eq("AWBW Portal: Your workshop variation idea has been published")
      expect(mail.body.encoded).to include("Hello <strong>Rosa</strong>", "Collage with Fabric", "Collage of Calm", workshop_variation_url(variation))
    end
  end

  describe "#workshop_variation_promoted_fyi" do
    let(:submitter) { create(:user) }
    let(:variation) do
      create(:workshop_variation, name: "Collage with Fabric",
             workshop_variation_idea: create(:workshop_variation_idea, created_by: submitter))
    end
    let(:notification) do
      create(:notification, kind: "workshop_variation_promoted_fyi", noticeable: variation,
             recipient_role: "admin", recipient_email: EmailConfigHelpers::PROGRAMS_EMAIL)
    end
    let(:mail) { described_class.workshop_variation_promoted_fyi(notification) }

    it "names the variation and submitter and links the original idea" do
      expect { mail.deliver_now }.not_to raise_error
      expect(mail.to).to eq([ EmailConfigHelpers::PROGRAMS_EMAIL ])
      expect(mail.subject).to eq("#{described_class::FYI_PREFIX} Workshop variation idea published: Collage with Fabric")
      expect(mail.body.encoded).to include("Idea submitted by #{submitter.full_name}", "View original idea")
    end
  end

  describe "#reset_password_fyi" do
    let(:user) { create(:user, email: "user@example.com") }
    let(:notification) { create(:notification, kind: "reset_password_fyi", noticeable: user) }
    let(:mail) { described_class.reset_password_fyi(notification) }

    subject(:mail) { described_class.reset_password_fyi(notification) }

    it "renders the headers" do
      expect(mail.subject).to include("AWBW Portal:")
      expect(mail.subject).to include("password reset")
      expect(mail.subject).to include(notification.noticeable.full_name)
      expect(mail.to).to eq([ EmailConfigHelpers::PROGRAMS_EMAIL ])
      expect(mail.from).to eq([ EmailConfigHelpers::PROGRAMS_EMAIL ])
      expect(mail.reply_to).to eq([ EmailConfigHelpers::PROGRAMS_EMAIL ])
    end

    it "renders the body" do
      # user.send_reset_password_instructions
      # user.reload
      expect(mail.body.encoded).to match("requested a password reset")
      # expect(mail.body.encoded).to match(user.reset_password_token)
    end

    it "includes the user email in the email body" do
      expect(mail.body.encoded).to include("user@example.com")
    end

    it "delivers the email" do
      expect {
        mail.deliver_now
      }.to change { ActionMailer::Base.deliveries.count }.by(1)
    end

    context "when the user's person has an avatar attached" do
      let(:user) { create(:user, :with_person, email: "user@example.com") }

      before do
        user.person.avatar.attach(
          io: Rails.root.join("spec/fixtures/files/sample.png").open,
          filename: "sample.png",
          content_type: "image/png"
        )
      end

      it "renders without touching the avatar" do
        expect(mail.body.encoded).to match("requested a password reset")
        expect(mail.body.encoded).not_to include("Avatar")
      end
    end
  end

  describe "form submission emails" do
    let(:form) { create(:form, name: "Volunteer interest") }
    let(:person) { create(:person, first_name: "Dana", last_name: "Volunteer", email: "dana@example.com") }
    let(:submission) do
      s = FormSubmission.create!(form: form, person: person, role: "public")
      field = create(:form_field, form: form, name: "Why volunteer?")
      s.persist_answer(field, "I care about the mission.")
      s
    end

    describe "#form_submission_confirmation" do
      let(:notification) do
        create(:notification, kind: "form_submission_confirmation", noticeable: submission,
               recipient_role: "person", recipient_email: person.email)
      end
      let(:mail) { described_class.form_submission_confirmation(notification) }

      it "thanks the submitter and names the form" do
        expect(mail.to).to include("dana@example.com")
        expect(mail.subject).to include("Volunteer interest")
        expect(mail.body.encoded).to include("Dana")
      end
    end

    describe "#form_submission_confirmation_fyi" do
      let(:notification) do
        create(:notification, kind: "form_submission_confirmation_fyi", noticeable: submission)
      end
      let(:mail) { described_class.form_submission_confirmation_fyi(notification) }

      it "names the submitter and lists their answers" do
        expect(mail.subject).to include("New form submission")
        expect(mail.subject).to include("Dana Volunteer")
        expect(mail.body.encoded).to include("I care about the mission.")
      end

      it "shows sector names instead of the stored ids" do
        sector = create(:sector, name: "Domestic violence")
        field = create(:form_field, form: form, name: "Primary sector", field_identifier: "primary_sector")
        submission.persist_answer(field, sector.id.to_s)

        expect(mail.body.encoded).to include("Domestic violence")
        # Scoped to the answer cell: the layout's Outlook <o:PixelsPerInch>96</...> would match an id of 96.
        expect(mail.html_part.body.decoded).not_to match(%r{>\s*#{sector.id}\s*</td>})
      end
    end
  end
end
