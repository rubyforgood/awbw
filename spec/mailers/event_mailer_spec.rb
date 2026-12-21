require "rails_helper"

RSpec.describe EventMailer, type: :mailer do
  describe "#event_registration_confirmation" do
    let(:event_registration) { create(:event_registration) }
    let(:mail) { described_class.event_registration_confirmation(event_registration) }

    it "renders without raising" do
      expect { mail.deliver_now }.not_to raise_error
    end

    it "sends to the registrant" do
      expect(mail.to).to eq([ event_registration.registrant.preferred_email ])
    end

    it "includes the event title in the subject" do
      expect(mail.subject).to include(event_registration.event.title)
    end

    context "for a duplicate submission" do
      let(:event_registration) { create(:event_registration, scholarship_requested: true) }
      let(:mail) do
        described_class.event_registration_confirmation(event_registration, duplicate: true,
                                                                            changes_message: "Scholarship now requested")
      end

      it "flags the subject and body as a duplicate and lists what changed" do
        expect(mail.subject).to eq("AWBW Portal: DUPLICATE event scholarship registration received for #{event_registration.event.title} (scholarship now requested)")
        [ mail.html_part, mail.text_part ].each do |part|
          expect(part.body.decoded).to include("DUPLICATE event registration received")
          expect(part.body.decoded).to include("still registered just once")
          expect(part.body.decoded).to include("Scholarship now requested")
        end
      end

      it "still sends to the registrant" do
        expect(mail.to).to eq([ event_registration.registrant.preferred_email ])
      end
    end

    it "doesn't mention a duplicate on a first registration" do
      expect(mail.subject).not_to include("DUPLICATE")
      expect(mail.html_part.body.decoded).not_to include("DUPLICATE")
    end

    context "when a scholarship was not requested" do
      let(:event_registration) { create(:event_registration, scholarship_requested: false) }

      it "labels the subject as a plain event registration" do
        expect(mail.subject).to include("Event registration received")
        expect(mail.subject).not_to include("scholarship")
      end
    end

    context "when a scholarship was requested" do
      let(:event_registration) { create(:event_registration, scholarship_requested: true) }

      it "labels the subject as an event scholarship registration" do
        expect(mail.subject).to include("Event scholarship registration received")
      end
    end

    it "includes the event title in the body" do
      expect(mail.body.encoded).to include(event_registration.event.title)
    end

    it "includes the registrant name in the body" do
      expect(mail.body.encoded).to include(event_registration.registrant.first_name)
    end

    it "links to the registrant's ticket" do
      expect(mail.body.encoded).to include("/registration/#{event_registration.slug}")
    end

    it "offers only the ticket call to action, not a separate event link" do
      body = mail.body.encoded

      expect(body).to include("View ticket")
      expect(body).not_to include("View event")
    end

    context "when the event has a rhino_description" do
      let(:event) { create(:event, rhino_description: "Join us for an art healing workshop") }
      let(:event_registration) { create(:event_registration, event: event) }

      it "includes the rhino_description in the body" do
        expect(mail.body.encoded).to include("Join us for an art healing workshop")
      end
    end

    context "when the event has no rhino_description" do
      let(:event_registration) { create(:event_registration) }

      it "does not include the Details section" do
        expect(mail.body.encoded).not_to include("<strong>Details</strong>")
      end
    end

    context "for a virtual event" do
      let(:event) { create(:event, videoconference_url: "https://zoom.us/j/123", videoconference_label: "Zoom", videoconference_passcode: "secret123") }
      let(:event_registration) { create(:event_registration, event: event) }

      it "shows the platform label as plain text" do
        expect(mail.html_part.body.encoded).to include("Zoom")
        expect(mail.text_part.body.encoded).to include("Zoom")
      end

      it "does not include the join link, meeting ID, or passcode" do
        body = mail.body.encoded
        expect(body).not_to include("https://zoom.us/j/123")
        expect(body).not_to include("secret123")
        expect(body).not_to include("Meeting ID")
      end
    end

    context "when the event is CE-eligible and has deadlines" do
      let(:event) do
        create(:event, ce_hours_offered: 6,
                       ce_hours_request_deadline: Date.new(2026, 7, 1),
                       ce_payment_due_deadline: Date.new(2026, 8, 15))
      end
      let(:event_registration) { create(:event_registration, event: event) }

      it "surfaces both CE deadlines in the body" do
        expect(mail.body.encoded).to include("Request CE credit by")
        expect(mail.body.encoded).to include("July 1, 2026")
        expect(mail.body.encoded).to include("CE payment due by")
        expect(mail.body.encoded).to include("August 15, 2026")
      end
    end

    context "when the event is not CE-eligible" do
      let(:event) { create(:event, ce_hours_offered: nil, ce_hours_request_deadline: Date.new(2026, 7, 1)) }
      let(:event_registration) { create(:event_registration, event: event) }

      it "omits the CE deadlines" do
        expect(mail.body.encoded).not_to include("Request CE credit by")
      end
    end

    context "for an on-demand facilitator training" do
      let(:event) { create(:event, on_demand: true, facilitator_training: true) }
      let(:event_registration) { create(:event_registration, event: event) }
      let(:bodies) { [ mail.html_part, mail.text_part ].map { |part| part.body.decoded.force_encoding("UTF-8").squish } }

      it "explains when the login arrives and how long the training window is" do
        expect(bodies).to all(include("Thank you for registering for the AWBW On-Demand Windows Facilitator Training!"))
        expect(bodies).to all(include("Within 3 business days of submitting your registration"))
        expect(bodies).to all(include("You’ll have three weeks to complete the training"))
        expect(bodies.join).not_to include("This message confirms your registration")
      end

      it "shows the holiday closure through January 3 Pacific" do
        travel_to Time.utc(2027, 1, 4, 7, 59) do
          expect(bodies).to all(include("Holiday closure:"))
        end
      end

      it "drops the holiday closure once the office reopens" do
        travel_to Time.utc(2027, 1, 4, 8, 0) do
          expect(bodies.join).not_to include("Holiday closure:")
          expect(bodies).to all(include("Within 3 business days of submitting your registration"))
        end
      end

      it "names the configured contact and signs off as them" do
        allow(ENV).to receive(:[]).and_call_original
        allow(ENV).to receive(:[]).with("ON_DEMAND_CONTACT_NAME").and_return("Umberto")
        allow(ENV).to receive(:[]).with("ON_DEMAND_CONTACT_EMAIL").and_return("on-demand@example.test")

        expect(bodies.first).to include("please contact Umberto at <a href=\"mailto:on-demand@example.test\">")
        expect(bodies.last).to include("please contact Umberto at on-demand@example.test.", "All the best, Umberto")
      end

      it "falls back to the trainings mailbox with no contact configured" do
        allow(ENV).to receive(:[]).and_call_original
        allow(ENV).to receive(:[]).with("ON_DEMAND_CONTACT_NAME").and_return(nil)
        allow(ENV).to receive(:[]).with("ON_DEMAND_CONTACT_EMAIL").and_return(nil)

        expect(bodies.last).to include("please contact us at #{Setting.trainings_email}.", "All the best, The AWBW team")
      end
    end

    it "leaves the on-demand details out for live trainings and other on-demand events" do
      [ { on_demand: false, facilitator_training: true }, { on_demand: true, facilitator_training: false } ].each do |kind|
        registration = create(:event_registration, event: create(:event, **kind))
        body = described_class.event_registration_confirmation(registration).body.encoded

        expect(body).to include("This message confirms your registration")
        expect(body).not_to include("What happens next?")
        expect(body).not_to include("Holiday closure:")
      end
    end
  end

  describe "event times for a registrant with no login" do
    let(:event) do
      create(:event, start_date: Time.utc(2027, 7, 10, 17), end_date: Time.utc(2027, 7, 10, 19),
                     registration_close_date: Time.utc(2027, 7, 9, 17))
    end
    let(:event_registration) { create(:event_registration, event: event, registrant: create(:person_without_user)) }

    it "shows Pacific time in the confirmation, reminder, and cancellation" do
      mails = [ described_class.event_registration_confirmation(event_registration),
                described_class.event_registration_reminder(event_registration),
                described_class.event_registration_cancelled(event_registration) ]

      mails.flat_map { |mail| [ mail.html_part, mail.text_part ] }.each do |part|
        expect(part.body.decoded).to include("10 am - 12 pm PDT")
        expect(part.body.decoded).not_to include("UTC")
      end
    end
  end

  describe "#bulk_payment_confirmation" do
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
      s.form_answers.create!(form_field: form.form_fields.find_by(field_identifier: "payment_method"), submitted_answer: "Check")
      s
    end
    let(:mail) { described_class.bulk_payment_confirmation(submission) }

    it "renders without raising" do
      expect { mail.deliver_now }.not_to raise_error
    end

    it "sends to the payer" do
      expect(mail.to).to eq([ person.preferred_email ])
    end

    it "includes the event title in the subject" do
      expect(mail.subject).to include(event.title)
    end

    it "includes the number of attendees and payment method in the body" do
      body = mail.body.encoded
      expect(body).to include("4")
      expect(body).to include("Check")
    end

    it "includes the submitted payment total in the body" do
      # Event cost (1099¢) × 4 attendees = $43.96
      expect(mail.body.encoded).to include("$43.96")
    end

    it "frames it as a submission received (not a processed payment) in the subject" do
      expect(mail.subject).to include("Payment submission received")
    end

    it "links to the payer's invoice" do
      body = mail.body.encoded
      expect(body).to include("View invoice")
      expect(body).to include("/events/#{event.id}/invoice")
      expect(body).to include("submission_id=#{submission.id}")
    end
  end

  describe "#event_registration_reminder" do
    let(:event_registration) { create(:event_registration) }
    let(:mail) { described_class.event_registration_reminder(event_registration) }

    it "renders without raising" do
      expect { mail.deliver_now }.not_to raise_error
    end

    it "sends to the registrant" do
      expect(mail.to).to eq([ event_registration.registrant.preferred_email ])
    end

    it "includes the event title in the subject" do
      expect(mail.subject).to include(event_registration.event.title)
    end

    it "includes the event title in the body" do
      expect(mail.body.encoded).to include(event_registration.event.title)
    end

    it "includes the registrant name in the body" do
      expect(mail.body.encoded).to include(event_registration.registrant.first_name)
    end

    context "when the event is CE-eligible and has deadlines" do
      let(:event) do
        create(:event, ce_hours_offered: 6,
                       ce_hours_request_deadline: Date.new(2026, 7, 1),
                       ce_payment_due_deadline: Date.new(2026, 8, 15))
      end
      let(:event_registration) { create(:event_registration, event: event) }

      it "surfaces both CE deadlines in the body" do
        expect(mail.body.encoded).to include("Request CE credit by")
        expect(mail.body.encoded).to include("July 1, 2026")
        expect(mail.body.encoded).to include("CE payment due by")
        expect(mail.body.encoded).to include("August 15, 2026")
      end

      context "with the CE deadlines hidden" do
        let(:mail) { described_class.event_registration_reminder(event_registration, hide_ce_deadlines: true) }

        it "omits them from the HTML and plain-text bodies" do
          expect(mail.html_part.body.encoded).not_to include("Request CE credit by")
          expect(mail.text_part.body.encoded).not_to include("Request CE credit by")
        end

        it "still renders them, hidden, in preview mode so the live toggle can reveal them" do
          preview = described_class.event_registration_reminder(event_registration, hide_ce_deadlines: true, preview: true)
          box = Nokogiri::HTML(preview.html_part.body.decoded).at_css("#reminder-ce-deadlines")
          expect(box["style"]).to include("display: none")
          expect(box.text).to include("Request CE credit by")
        end
      end
    end

    context "with a custom subject" do
      let(:mail) { described_class.event_registration_reminder(event_registration, custom_subject: "Don't forget us tomorrow!") }

      it "uses the custom subject verbatim" do
        expect(mail.subject).to eq("Don't forget us tomorrow!")
      end
    end

    context "with a blank custom subject" do
      let(:mail) { described_class.event_registration_reminder(event_registration, custom_subject: " ") }

      it "falls back to the default portal subject" do
        expect(mail.subject).to include("Reminder: #{event_registration.event.title}")
      end
    end

    context "for a virtual event" do
      let(:event) { create(:event, videoconference_url: "https://zoom.us/j/123", videoconference_label: "Zoom") }
      let(:event_registration) { create(:event_registration, event: event) }

      it "shows the event's platform label as plain text" do
        expect(mail.html_part.body.encoded).to include("Zoom")
      end

      it "does not link to the videoconference URL" do
        expect(mail.html_part.body.encoded).not_to include("https://zoom.us/j/123")
      end
    end

    context "for a multi-day event" do
      let(:event) do
        create(:event,
          start_date: Time.zone.local(2026, 8, 16, 19, 0),
          end_date: Time.zone.local(2026, 8, 17, 21, 0))
      end
      let(:event_registration) { create(:event_registration, event: event) }

      it "shows the dates as a single hyphenated range, not one line per day" do
        expect(mail.html_part.body.encoded).to include("August 16-17")
      end
    end

    # The deadline reaches registrants through the composed message (see
    # ApplicationHelper#default_reminder_message), not a template block — so it
    # survives the event-details card being hidden, which is the on-demand case.
    context "when the event has a completion deadline" do
      let(:event) { create(:event, completion_deadline: Date.new(2026, 8, 30)) }
      let(:event_registration) { create(:event_registration, event: event) }
      let(:mail) do
        described_class.event_registration_reminder(
          event_registration,
          custom_message: "Please complete it by <strong>August 30, 2026</strong>.",
          hide_event_card: true
        )
      end

      it "carries the deadline in the HTML body with the card hidden" do
        expect(mail.html_part.body.encoded).to include("August 30, 2026")
      end

      it "carries the deadline in the plain-text body with the card hidden" do
        expect(mail.text_part.body.encoded).to include("August 30, 2026")
      end

      it "states it exactly once" do
        expect(mail.html_part.body.encoded.scan("August 30, 2026").size).to eq(1)
      end
    end

    context "for an on-demand event" do
      let(:event) { create(:event, title: "Self-Paced Training", start_date: Time.zone.local(2026, 8, 7, 18, 0), on_demand: true) }
      let(:event_registration) { create(:event_registration, event: event) }

      # Matches the subject the compose page pre-fills, so preview and send agree.
      it "omits the date from the default subject" do
        expect(mail.subject).to eq("AWBW Portal: Reminder: Self-Paced Training")
      end
    end

    context "with a custom message" do
      let(:mail) { described_class.event_registration_reminder(event_registration, custom_message: custom_message) }
      let(:custom_message) { "Please bring <strong>your art supplies</strong>." }

      it "includes the message in the HTML body" do
        expect(mail.html_part.body.encoded).to include("Please bring <strong>your art supplies</strong>.")
      end

      it "includes the message text in the plain-text body" do
        expect(mail.text_part.body.encoded).to include("Please bring your art supplies.")
      end

      it "keeps apostrophes, ampersands and quotes readable in the plain-text body" do
        mail = described_class.event_registration_reminder(event_registration, custom_message: "Don't forget pens & \"paper\"")

        expect(mail.text_part.body.decoded).to include("Don't forget pens & \"paper\"")
      end

      it "strips disallowed HTML from the message" do
        mail = described_class.event_registration_reminder(event_registration, custom_message: "Hi<script>alert(1)</script>")
        expect(mail.html_part.body.encoded).to include("Hi")
        expect(mail.html_part.body.encoded).not_to include("<script>")
      end
    end

    context "without a custom message" do
      it "does not render the custom-message container" do
        expect(mail.html_part.body.encoded).not_to include("reminder-custom-message")
      end
    end

    context "in preview mode" do
      let(:mail) { described_class.event_registration_reminder(event_registration, preview: true) }

      it "renders the custom-message container even when blank" do
        expect(mail.html_part.body.encoded).to include("reminder-custom-message")
      end
    end

    context "with the event card hidden" do
      let(:event) { create(:event, title: "Confidential Retreat") }
      let(:event_registration) { create(:event_registration, event: event) }
      let(:mail) { described_class.event_registration_reminder(event_registration, hide_event_card: true) }

      it "renders without raising" do
        expect { mail.deliver_now }.not_to raise_error
      end

      it "omits the grey event-details card from the HTML body" do
        # #166534 is the card's green event-title colour — present only inside the card.
        expect(mail.html_part.body.encoded).not_to include("#166534")
        expect(mail.html_part.body.encoded).not_to include("Confidential Retreat")
      end

      it "omits the event details from the plain-text body" do
        expect(mail.text_part.body.encoded).not_to include("Confidential Retreat")
      end

      context "in preview mode" do
        let(:mail) { described_class.event_registration_reminder(event_registration, hide_event_card: true, preview: true) }

        it "still renders the card markup (hidden), so the live toggle can reveal it" do
          expect(mail.html_part.body.encoded).to include("reminder-event-card")
          expect(mail.html_part.body.encoded).to include("#166534")
        end
      end
    end

    context "by default" do
      it "includes the View ticket button in the HTML body" do
        expect(mail.html_part.body.encoded).to include("View ticket")
      end

      it "includes the ticket link in the plain-text body" do
        expect(mail.text_part.body.encoded).to include("View your ticket")
      end
    end

    context "with the ticket button hidden" do
      let(:mail) { described_class.event_registration_reminder(event_registration, hide_ticket_button: true) }

      it "renders without raising" do
        expect { mail.deliver_now }.not_to raise_error
      end

      it "omits the View ticket button from the HTML body" do
        expect(mail.html_part.body.encoded).not_to include("View ticket")
      end

      it "omits the ticket link from the plain-text body" do
        expect(mail.text_part.body.encoded).not_to include("View your ticket")
      end

      context "in preview mode" do
        let(:mail) { described_class.event_registration_reminder(event_registration, hide_ticket_button: true, preview: true) }

        it "still renders the button markup (hidden), so the live toggle can reveal it" do
          expect(mail.html_part.body.encoded).to include("reminder-ticket-button")
          expect(mail.html_part.body.encoded).to include("View ticket")
        end
      end
    end
  end

  describe "#event_registration_reminder_fyi" do
    let(:event) { create(:event, title: "Art Workshop") }
    let(:recipient_labels) { [ "Alex Rivera <alex@example.org>", "Sam Lee <sam@example.org>" ] }
    let(:mail) { described_class.event_registration_reminder_fyi(event, recipient_labels, custom_message: "See you soon!") }

    it "renders without raising" do
      expect { mail.deliver_now }.not_to raise_error
    end

    it "is sent to the admin reply-to address" do
      expect(mail.to).to eq([ EmailConfigHelpers::PROGRAMS_EMAIL ])
    end

    it "summarizes the count and event in the subject" do
      expect(mail.subject).to include("[FYI]")
      expect(mail.subject).to include("2 registrants")
      expect(mail.subject).to include("Art Workshop")
    end

    it "lists every recipient in the body" do
      expect(mail.html_part.body.encoded).to include("Alex Rivera").and include("Sam Lee")
      expect(mail.text_part.body.encoded).to include("Alex Rivera <alex@example.org>")
    end

    it "includes the custom message and event title" do
      expect(mail.html_part.body.encoded).to include("See you soon!")
      expect(mail.html_part.body.encoded).to include("Art Workshop")
    end

    it "includes the event details in the plain-text body" do
      expect(mail.text_part.body.encoded).to include(event.decorate.labelled_cost)
    end

    it "uses the singular noun for a single recipient" do
      mail = described_class.event_registration_reminder_fyi(event, [ "Alex Rivera <alex@example.org>" ])
      expect(mail.subject).to include("1 registrant ")
    end

    context "with the event card hidden" do
      let(:mail) { described_class.event_registration_reminder_fyi(event, recipient_labels, hide_event_card: true) }

      it "omits the event-details card, matching what registrants received" do
        # #166534 is the card's green event-title colour — present only inside the card.
        expect(mail.html_part.body.encoded).not_to include("#166534")
      end

      it "still names the event and lists recipients" do
        expect(mail.html_part.body.encoded).to include("Art Workshop")
        expect(mail.html_part.body.encoded).to include("Alex Rivera")
      end

      it "omits the event details from the plain-text body" do
        expect(mail.text_part.body.encoded).not_to include(event.decorate.labelled_cost)
      end

      # The event title sits inside the hidden section too, so this guards the
      # summary line above it from being swallowed along with the card.
      it "still names the event and lists recipients in the plain-text body" do
        expect(mail.text_part.body.encoded).to include("Art Workshop")
        expect(mail.text_part.body.encoded).to include("Alex Rivera <alex@example.org>")
      end
    end

    context "with the ticket button hidden" do
      let(:mail) { described_class.event_registration_reminder_fyi(event, recipient_labels, hide_ticket_button: true) }

      it "omits the View ticket link note, matching what registrants received" do
        expect(mail.html_part.body.encoded).not_to include("View ticket")
        expect(mail.text_part.body.encoded).not_to include("View ticket")
      end
    end

    context "by default" do
      it "notes each registrant received a View ticket link" do
        expect(mail.html_part.body.encoded).to include("View ticket")
        expect(mail.text_part.body.encoded).to include("View ticket")
      end
    end
  end

  # Every event email sends from the unattended mailbox but points replies at the
  # staffed one. The two addresses used to come from the same env var, so setting
  # it collapsed them and the no-reply intent disappeared.
  describe "sender and reply-to addresses" do
    let(:event_registration) { create(:event_registration) }

    def expect_no_reply_sender(mail)
      expect(mail.from).to eq([ EmailConfigHelpers::NO_REPLY_EMAIL ])
      expect(mail.reply_to).to eq([ EmailConfigHelpers::PROGRAMS_EMAIL ])
    end

    it "splits them on a registration confirmation" do
      expect_no_reply_sender(described_class.event_registration_confirmation(event_registration))
    end

    it "splits them on a registration reminder" do
      expect_no_reply_sender(described_class.event_registration_reminder(event_registration))
    end

    it "splits them on a registration cancellation" do
      expect_no_reply_sender(described_class.event_registration_cancelled(event_registration))
    end

    it "splits them on the admin reminder FYI, which is also addressed to the staffed mailbox" do
      mail = described_class.event_registration_reminder_fyi(event_registration.event, [ "Alex <alex@example.org>" ])

      expect_no_reply_sender(mail)
      expect(mail.to).to eq([ EmailConfigHelpers::PROGRAMS_EMAIL ])
    end

    it "keeps the no-reply sender when only REPLY_TO_EMAIL is configured" do
      stub_email_config(programs: nil, no_reply: EmailConfigHelpers::NO_REPLY_EMAIL)
      allow(ENV).to receive(:[]).with("REPLY_TO_EMAIL").and_return(EmailConfigHelpers::PROGRAMS_EMAIL)

      expect_no_reply_sender(described_class.event_registration_confirmation(event_registration))
    end
  end
end
