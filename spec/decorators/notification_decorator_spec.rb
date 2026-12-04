require "rails_helper"

RSpec.describe NotificationDecorator, type: :decorator do
  describe "#sender_name" do
    it "names the staff member who sent it" do
      sender = build_stubbed(:user, first_name: "Dana", last_name: "Sender", person: nil)

      expect(build_stubbed(:notification, sender: sender).decorate.sender_name).to eq("Dana Sender")
    end

    it "falls back to the portal when nobody sent it by hand" do
      expect(build_stubbed(:notification, sender: nil).decorate.sender_name).to eq("AWBW Portal")
    end
  end

  describe "#title" do
    it "references the subject record when one is linked" do
      notification = build_stubbed(:notification, noticeable_type: "Person", noticeable_id: 42)

      expect(notification.decorate.title).to eq("Re Person #42")
    end

    it "falls back to the recipient when the subject record was deleted (nullified)" do
      notification = build_stubbed(:notification, noticeable: nil, recipient_email: "kim@example.com")

      expect(notification.decorate.title).to eq("Re kim@example.com")
    end
  end

  describe "#body_text" do
    it "returns the stored plain-text body" do
      notification = build_stubbed(:notification, email_body_html: "<p>Hi</p>", email_body_text: "Hi there")

      expect(notification.decorate.body_text).to eq("Hi there")
    end

    it "reads an HTML-only email as plain text" do
      html = <<~HTML
        <!doctype html>
        <html><head><style>body { color: #333; }</style></head>
        <body><h1>We received your message</h1><p>Hello Kim,</p><p>Line one<br>line two &amp; more</p></body></html>
      HTML
      notification = build_stubbed(:notification, email_body_html: html, email_body_text: html)

      expect(notification.decorate.body_text).to eq("We received your message\nHello Kim,\nLine one\nline two & more")
    end

    it "breaks the line at a stray <br> in a plain-text body" do
      notification = build_stubbed(:notification, email_body_text: "Thu, Jul 23 @ 9 am<br>Fri, Jul 24 @ 4:30 pm PDT")

      expect(notification.decorate.body_text).to eq("Thu, Jul 23 @ 9 am\nFri, Jul 24 @ 4:30 pm PDT")
    end

    it "decodes HTML codes in a plain-text body" do
      notification = build_stubbed(:notification, email_body_text: "you&#39;re in &amp; &quot;set&quot;&nbsp;now")

      expect(notification.decorate.body_text).to eq("you're in & \"set\" now")
    end

    it "is nil without a body" do
      expect(build_stubbed(:notification, email_body_text: nil).decorate.body_text).to be_nil
    end
  end

  describe "#page_title_label" do
    it "names the subject and recipient" do
      notification = build_stubbed(:notification, email_subject: "Your ticket", person: nil, recipient_email: "kim@example.com")

      expect(notification.decorate.page_title_label).to eq("Your ticket · kim@example.com")
    end

    it "marks a notification with no subject yet as undelivered" do
      notification = build_stubbed(:notification, email_subject: nil, custom_subject: nil, person: nil, recipient_email: "kim@example.com")

      expect(notification.decorate.page_title_label).to eq("Undelivered · kim@example.com")
    end
  end

  describe "#pending_label" do
    it "shows the created date since a pending send has no delivered date" do
      notification = build_stubbed(:notification, created_at: Time.utc(2026, 8, 12, 18))

      expect(Time.use_zone("Pacific Time (US & Canada)") { notification.decorate.pending_label }).to eq("Pending (8/12/26 11:00 AM)")
    end
  end

  describe "queued time zone" do
    it "shows the queued time in the current user's time zone" do
      notification = build_stubbed(:notification, created_at: Time.utc(2026, 8, 12, 18))

      label = Time.use_zone("Eastern Time (US & Canada)") { notification.decorate.pending_label }

      expect(label).to eq("Pending (8/12/26 2:00 PM)")
    end
  end

  describe "#delivered_at_label" do
    it "shows the exact sent date and time in the current time zone" do
      notification = build_stubbed(:notification, delivered_at: Time.utc(2026, 8, 12, 18, 5))

      expect(Time.use_zone("Pacific Time (US & Canada)") { notification.decorate.delivered_at_label }).to eq("August 12, 2026 11:05 AM PDT")
    end

    it "is nil when the email hasn't been delivered" do
      expect(build_stubbed(:notification, delivered_at: nil).decorate.delivered_at_label).to be_nil
    end
  end

  describe "#failed_label" do
    it "shows the created date, same as a pending send" do
      notification = build_stubbed(:notification, created_at: Time.utc(2026, 8, 12, 18), error_at: Time.utc(2026, 11, 13))

      expect(Time.use_zone("Pacific Time (US & Canada)") { notification.decorate.failed_label }).to eq("Failed (8/12/26 11:00 AM)")
    end
  end

  describe "#event" do
    it "resolves the event through an EventRegistration noticeable" do
      event = build_stubbed(:event)
      registration = build_stubbed(:event_registration, event: event)
      notification = build_stubbed(:notification, noticeable: registration)

      expect(notification.decorate.event).to eq(event)
    end

    it "is nil when the noticeable is not about an event" do
      notification = build_stubbed(:notification, noticeable: build_stubbed(:person))

      expect(notification.decorate.event).to be_nil
    end

    it "is nil when the noticeable was nullified" do
      notification = build_stubbed(:notification, noticeable: nil)

      expect(notification.decorate.event).to be_nil
    end
  end

  describe "#event_registration" do
    it "is the EventRegistration noticeable" do
      registration = build_stubbed(:event_registration)
      notification = build_stubbed(:notification, noticeable: registration)

      expect(notification.decorate.event_registration).to eq(registration)
    end

    it "is nil for a noticeable that isn't a registration" do
      notification = build_stubbed(:notification, noticeable: build_stubbed(:person))

      expect(notification.decorate.event_registration).to be_nil
    end
  end

  describe "#event_chip" do
    it "shows the event abbreviation for an event communication" do
      event = build_stubbed(:event, abbreviation: "TOS205", title: "Trauma of Separation 205")
      registration = build_stubbed(:event_registration, event: event)
      notification = build_stubbed(:notification, noticeable: registration)

      chip = notification.decorate.event_chip

      expect(chip).to include("TOS205")
      expect(chip).to include("Trauma of Separation 205")
    end

    it "links to the registration's edit page when asked" do
      event = build_stubbed(:event, abbreviation: "TOS205", title: "Trauma of Separation", start_date: Time.zone.local(2026, 10, 8))
      registration = build_stubbed(:event_registration, event: event)
      notification = build_stubbed(:notification, noticeable: registration)

      chip = Capybara.string(notification.decorate.event_chip(linked: true)).find("a")

      expect(chip[:href]).to eq(Rails.application.routes.url_helpers.edit_event_registration_path(registration))
      expect(chip[:title]).to eq("Registration for Trauma of Separation · October 2026")
    end

    it "stays a plain span even when linked if there is no registration to link to" do
      event = build_stubbed(:event, abbreviation: "TOS205")
      notification = build_stubbed(:notification, noticeable: build_stubbed(:form_submission, event: event))

      chip = notification.decorate.event_chip(linked: true)

      expect(chip).to include("TOS205")
      expect(chip).not_to include("<a")
    end

    it "is blank for a communication that isn't about an event" do
      notification = build_stubbed(:notification, noticeable: build_stubbed(:person))

      expect(notification.decorate.event_chip).to eq("")
    end
  end

  describe "#row_class" do
    it "tints the row amber for an email stuck pending past the grace period" do
      notification = build_stubbed(:notification, delivered_at: nil, error_at: nil, created_at: 2.hours.ago)

      expect(notification.decorate.row_class).to eq("bg-amber-50 hover:bg-amber-100")
    end

    it "tints the row red for a failed email" do
      notification = build_stubbed(:notification, delivered_at: nil, error_at: Time.current)

      expect(notification.decorate.row_class).to eq("bg-red-50 hover:bg-red-100")
    end

    it "uses the default hover treatment for a fresh in-flight send" do
      notification = build_stubbed(:notification, delivered_at: nil, error_at: nil, created_at: 5.minutes.ago)

      expect(notification.decorate.row_class).to eq("hover:bg-gray-50")
    end

    it "uses the default hover treatment once delivered" do
      notification = build_stubbed(:notification, delivered_at: Time.current)

      expect(notification.decorate.row_class).to eq("hover:bg-gray-50")
    end

    it "uses the default hover treatment for an archived (pre-launch) email" do
      notification = build_stubbed(:notification, delivered_at: nil, error_at: nil, created_at: Date.new(2025, 12, 1))

      expect(notification.decorate.row_class).to eq("hover:bg-gray-50")
    end
  end

  describe "#card_bg_class" do
    it "uses the amber warning background for an email stuck pending past the grace period" do
      notification = build_stubbed(:notification, delivered_at: nil, error_at: nil, created_at: 2.hours.ago)

      expect(notification.decorate.card_bg_class).to eq("bg-amber-50 border-amber-300")
    end

    it "uses the red error background for a failed email" do
      notification = build_stubbed(:notification, delivered_at: nil, error_at: Time.current)

      expect(notification.decorate.card_bg_class).to eq("bg-red-50 border-red-300")
    end

    it "uses the notifications domain colour for a fresh in-flight send" do
      notification = build_stubbed(:notification, delivered_at: nil, error_at: nil, created_at: 5.minutes.ago)

      expect(notification.decorate.card_bg_class).to eq("#{DomainTheme.bg_class_for(:notifications)} border-gray-200")
    end

    it "uses the notifications domain colour once delivered" do
      notification = build_stubbed(:notification, delivered_at: Time.current)

      expect(notification.decorate.card_bg_class).to eq("#{DomainTheme.bg_class_for(:notifications)} border-gray-200")
    end

    it "uses the notifications domain colour for an archived (pre-launch) email" do
      notification = build_stubbed(:notification, delivered_at: nil, error_at: nil, created_at: Date.new(2025, 12, 1))

      expect(notification.decorate.card_bg_class).to eq("#{DomainTheme.bg_class_for(:notifications)} border-gray-200")
    end
  end

  describe "#from_name / #to_name" do
    let(:sender) { build_stubbed(:user, first_name: "Dana", last_name: "Sender", person: nil) }

    it "puts the sender on From and the recipient on To for an outgoing communication" do
      notification = build_stubbed(:notification, sender: sender, recipient_email: "kim@example.com").decorate
      expect(notification.from_name).to eq("Dana Sender")
      expect(notification.to_name).to eq("kim@example.com")
    end

    it "flips them for an incoming communication — the person is From, the author is To" do
      notification = build_stubbed(:notification, :incoming, sender: sender, recipient_email: "kim@example.com").decorate
      expect(notification.from_name).to eq("kim@example.com")
      expect(notification.to_name).to eq("Dana Sender")
    end
  end

  describe "person-name resolution" do
    before { allow(Draper::ViewContext.current.send(:view_context)).to receive(:allowed_to?).with(:full_name?, anything).and_return(false) }

    it "shows the person's name and hovers the email when the recipient is on file" do
      create(:person, first_name: "Tiombe", last_name: "Wallace", email: "tiombe@example.com")
      decorated = create(:notification, recipient_email: "tiombe@example.com").decorate

      expect(decorated.to_name).to eq("Tiombe Wallace")
      expect(decorated.to_title).to eq("tiombe@example.com")
    end

    it "falls back to the raw email (no hover) when nobody matches" do
      decorated = build_stubbed(:notification, recipient_email: "stranger@example.com").decorate

      expect(decorated.to_name).to eq("stranger@example.com")
      expect(decorated.to_title).to be_nil
    end
  end

  describe "#to_person / #from_person" do
    it "puts the contact on the To side of an outgoing communication" do
      person = create(:person, email: "kim@example.com")
      decorated = create(:notification, recipient_email: "kim@example.com").decorate

      expect(decorated.to_person).to eq(person)
      expect(decorated.from_person).to be_nil
    end

    it "puts the contact on the From side of an incoming communication" do
      person = create(:person, email: "kim@example.com")
      decorated = create(:notification, :incoming, recipient_email: "kim@example.com").decorate

      expect(decorated.from_person).to eq(person)
      expect(decorated.to_person).to be_nil
    end

    it "has no person when the contact isn't on file" do
      decorated = build_stubbed(:notification, recipient_email: "stranger@example.com").decorate

      expect(decorated.to_person).to be_nil
      expect(decorated.from_person).to be_nil
    end
  end

  describe "#from_button_person / #to_button_person" do
    it "resolves the staff sender's person on the opposite side of an outgoing communication" do
      person = create(:person)
      sender = create(:user, person: person)
      contact = create(:person, email: "kim@example.com")
      decorated = create(:notification, sender: sender, recipient_email: "kim@example.com").decorate

      expect(decorated.from_button_person).to eq(person)
      expect(decorated.to_button_person).to eq(contact)
    end

    it "flips the sides for an incoming communication" do
      person = create(:person)
      sender = create(:user, person: person)
      contact = create(:person, email: "kim@example.com")
      decorated = create(:notification, :incoming, sender: sender, recipient_email: "kim@example.com").decorate

      expect(decorated.from_button_person).to eq(contact)
      expect(decorated.to_button_person).to eq(person)
    end

    it "has no person for the AWBW Portal side (no sender)" do
      decorated = build_stubbed(:notification, sender: nil, recipient_email: "stranger@example.com").decorate

      expect(decorated.from_button_person).to be_nil
      expect(decorated.to_button_person).to be_nil
    end
  end

  describe "#to_value / #from_value" do
    before { allow(Draper::ViewContext.current.send(:view_context)).to receive(:allowed_to?).with(:full_name?, anything).and_return(false) }

    it "links the resolved contact to their edit page" do
      person = create(:person, email: "kim@example.com")
      decorated = create(:notification, recipient_email: "kim@example.com").decorate

      expect(decorated.to_value).to include("href=\"#{Rails.application.routes.url_helpers.edit_person_path(person)}\"")
    end

    it "links an unresolved contact email as a mailto" do
      decorated = build_stubbed(:notification, recipient_email: "stranger@example.com").decorate

      expect(decorated.to_value).to include("href=\"mailto:stranger@example.com\"")
    end

    it "leaves the AWBW Portal side as plain text, not a link" do
      decorated = build_stubbed(:notification, sender: nil, recipient_email: "kim@example.com").decorate

      expect(decorated.from_value).to include("AWBW Portal")
      expect(decorated.from_value).not_to include("<a")
    end
  end

  describe "#audience" do
    it "is incoming for a communication the person sent" do
      expect(build_stubbed(:notification, :incoming).decorate.audience).to eq("incoming")
    end

    it "is fyi for an admin-directed communication" do
      expect(build_stubbed(:notification, recipient_role: "admin").decorate.audience).to eq("fyi")
    end

    it "is nil for a normal message to the person" do
      expect(build_stubbed(:notification, recipient_role: "person").decorate.audience).to be_nil
    end
  end

  describe "#channel_icon" do
    {
      "email" => "fa-envelope",
      "autoemail" => "fa-envelope",
      "phone" => "fa-phone",
      "text" => "fa-mobile-screen-button",
      "video" => "fa-video"
    }.each do |channel, icon_class|
      it "renders the solid #{icon_class} icon for the #{channel} channel" do
        html = build_stubbed(:notification, channel: channel).decorate.channel_icon
        expect(html).to include("fa-solid")
        expect(html).to include(icon_class)
      end
    end

    it "renders nothing for a blank or unknown channel" do
      expect(build_stubbed(:notification, channel: nil).decorate.channel_icon).to eq("")
    end
  end

  describe "#flag_badges" do
    it "shows a dark comms-colored Incoming pill for an incoming communication" do
      html = build_stubbed(:notification, :incoming).decorate.flag_badges
      expect(html).to include(DomainTheme.bg_class_for(:notifications, intensity: 600))
      expect(html).to include("Incoming")
    end

    it "shows a teal FYI pill for an admin-directed communication" do
      html = build_stubbed(:notification, recipient_role: "admin").decorate.flag_badges
      expect(html).to include("bg-teal-100")
      expect(html).to include("FYI")
    end

    it "shows a Bulk pill for a bulk communication, alongside FYI when it's an FYI copy" do
      html = build_stubbed(:notification, kind: "bulk_payment_confirmation_fyi", recipient_role: "admin").decorate.flag_badges
      expect(html).to include("Bulk")
      expect(html).to include("FYI")
    end

    it "shows only Bulk for the bulk copy sent to the person" do
      html = build_stubbed(:notification, kind: "bulk_payment_confirmation", recipient_role: "person").decorate.flag_badges
      expect(html).to include("Bulk")
      expect(html).not_to include("FYI")
      expect(html).not_to include("Incoming")
    end

    it "shows a Bulk pill for a send flagged via the bulk column, even when its kind isn't bulk_" do
      html = build_stubbed(:notification, :bulk, kind: "event_registration_reminder", recipient_role: "person").decorate.flag_badges
      expect(html).to include("Bulk")
      expect(html).not_to include("FYI")
      expect(html).not_to include("Incoming")
    end

    it "renders nothing for a plain message to the person" do
      expect(build_stubbed(:notification, recipient_role: "person").decorate.flag_badges).to eq("")
    end

    it "appends a caller-supplied class to each pill" do
      html = build_stubbed(:notification, :incoming).decorate.flag_badges(class: "mr-1")
      expect(html).to include("mr-1")
      expect(html).to include(DomainTheme.bg_class_for(:notifications, intensity: 600))
    end
  end
end
