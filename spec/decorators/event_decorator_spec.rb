require 'rails_helper'

RSpec.describe EventDecorator do
  describe "call-to-action styling" do
    it "keeps the legacy orange register button on the none template" do
      event = build(:event, template: "none").decorate
      expect(event).not_to be_branded_page
      expect(event.cta_classes(register: true)).to include("bg-accent")
      expect(event.cta_style).to eq(described_class::LEGACY_CTA_FONT)
    end

    it "keeps the legacy green view-ticket button on the none template" do
      event = build(:event, template: "none").decorate
      expect(event.cta_classes).to include("bg-success")
    end

    it "uses the gold brand CTA on a branded template" do
      event = build(:event, template: "hero").decorate
      expect(event).to be_branded_page
      expect(event.cta_classes(register: true)).to include("bg-brand-yellow-400")
      expect(event.cta_style).to be_nil
    end
  end

  describe "#registration_close_visible?" do
    it "is true for an upcoming event with a close date shown" do
      event = build(:event, autoshow_registration_close: true, registration_close_date: 1.day.from_now,
        start_date: 2.days.from_now, end_date: 3.days.from_now).decorate
      expect(event.registration_close_visible?).to be true
    end

    it "is false once the event has ended" do
      event = build(:event, :ended, autoshow_registration_close: true).decorate
      expect(event.registration_close_visible?).to be false
    end
  end

  describe "#cta_align_class" do
    it "left-aligns actions on the hero" do
      expect(build(:event, template: "hero").decorate.cta_align_class).to eq("items-start")
    end

    it "centers actions elsewhere" do
      expect(build(:event, template: "centered").decorate.cta_align_class).to eq("items-center")
    end
  end

  describe "#ended_notice_classes" do
    it "uses the legacy look on the none template" do
      event = build(:event, template: "none").decorate
      expect(event.ended_notice_classes).to include("border-brand-rust")
      expect(event.ended_notice_classes).not_to include("font-display")
    end

    it "uses the display font on a light branded template" do
      expect(build(:event, template: "editorial").decorate.ended_notice_classes).to include("font-display", "border-brand-rust")
    end

    it "uses gold on the navy hero" do
      expect(build(:event, template: "hero").decorate.ended_notice_classes).to include("text-brand-yellow-400")
    end
  end

  describe "#display_template" do
    it "returns the event's own template when it is a known key" do
      expect(build(:event, template: "editorial").decorate.display_template).to eq("editorial")
    end

    it "falls back to none for an unknown template" do
      event = build(:event, template: "bogus").decorate
      expect(event.display_template).to eq(Event::TEMPLATE_NONE)
      expect(event).not_to be_branded_page
    end
  end

  describe "#videoconference_domain" do
    it "extracts domain name from URL" do
      event = build(:event, videoconference_url: "https://www.zoom.us/j/123").decorate
      expect(event.videoconference_domain).to eq("Zoom")
    end

    it "handles URLs without www" do
      event = build(:event, videoconference_url: "https://meet.google.com/abc").decorate
      expect(event.videoconference_domain).to eq("Google")
    end

    it "uses the second-to-last label, ignoring other subdomains" do
      event = build(:event, videoconference_url: "https://abc.meet.com/x").decorate
      expect(event.videoconference_domain).to eq("Meet")
    end

    it "returns 'video call' for invalid URLs" do
      event = build(:event, videoconference_url: "not a url").decorate
      expect(event.videoconference_domain).to eq("video call")
    end
  end

  describe "#compact_label" do
    it "returns the abbreviation when present" do
      event = build(:event, title: "Trauma-Informed Onsite", abbreviation: "TOS205").decorate
      expect(event.compact_label).to eq("TOS205")
    end

    it "falls back to the full title when abbreviation is blank" do
      event = build(:event, title: "Trauma-Informed Onsite", abbreviation: "").decorate
      expect(event.compact_label).to eq("Trauma-Informed Onsite")
    end
  end

  describe "#chip_label" do
    it "returns the abbreviation when present" do
      event = build(:event, title: "Trauma-Informed Onsite", abbreviation: "TOS205").decorate
      expect(event.chip_label).to eq("TOS205")
    end

    it "falls back to the title with the start date when abbreviation is blank" do
      event = build(:event, title: "Trauma-Informed Onsite", abbreviation: "", start_date: Time.zone.local(2026, 10, 8)).decorate
      expect(event.chip_label).to eq("Trauma-Informed Onsite · Oct 8, 2026")
    end
  end

  describe "#title_with_month_year" do
    it "appends the start month and year in parentheses" do
      event = build(:event, title: "Facilitator Training", start_date: Time.zone.local(2026, 10, 3)).decorate
      expect(event.title_with_month_year).to eq("Facilitator Training (October 2026)")
    end

    it "falls back to the bare title when there is no start date" do
      event = build(:event, title: "Facilitator Training", start_date: nil).decorate
      expect(event.title_with_month_year).to eq("Facilitator Training")
    end

    it "skips the month for on-demand events, whose year-long span has no meaningful start month" do
      event = build(:event, title: "On-Demand Training 2026", on_demand: true,
                    start_date: Time.zone.local(2026, 1, 1)).decorate
      expect(event.title_with_month_year).to eq("On-Demand Training 2026")
    end
  end

  describe "#hover_title" do
    it "joins the title and start month and year with a dot" do
      event = build(:event, title: "Facilitator Training", start_date: Time.zone.local(2026, 10, 3)).decorate
      expect(event.hover_title).to eq("Facilitator Training · October 2026")
    end

    it "falls back to the bare title when there is no start date" do
      event = build(:event, title: "Facilitator Training", start_date: nil).decorate
      expect(event.hover_title).to eq("Facilitator Training")
    end

    it "skips the month for on-demand events" do
      event = build(:event, title: "On-Demand Training 2026", on_demand: true,
                    start_date: Time.zone.local(2026, 1, 1)).decorate
      expect(event.hover_title).to eq("On-Demand Training 2026")
    end
  end

  describe "#archive_status_label" do
    it "reads as Draft for an unpublished event" do
      event = build(:event, :unpublished).decorate
      expect(event.archive_status_label).to eq("Draft")
    end

    it "reads as Ended for a published event" do
      event = build(:event, :published).decorate
      expect(event.archive_status_label).to eq("Ended")
    end
  end

  describe "#videoconference_room" do
    it "pulls the Zoom meeting ID from the join URL and groups the digits" do
      event = build(:event, videoconference_url: "https://awbw-org.zoom.us/j/88285411273").decorate
      expect(event.videoconference_room).to eq({ label: "Meeting ID", value: "882 8541 1273" })
    end

    it "ignores a Zoom pwd query param" do
      event = build(:event, videoconference_url: "https://us02web.zoom.us/j/1234567890?pwd=abc123").decorate
      expect(event.videoconference_room).to eq({ label: "Meeting ID", value: "123 456 7890" })
    end

    it "pulls the meeting code from a Google Meet URL" do
      event = build(:event, videoconference_url: "https://meet.google.com/abc-defg-hij").decorate
      expect(event.videoconference_room).to eq({ label: "Meeting code", value: "abc-defg-hij" })
    end

    it "returns nil for an unrecognized platform" do
      event = build(:event, videoconference_url: "https://example.com/room/42").decorate
      expect(event.videoconference_room).to be_nil
    end

    it "returns nil when there is no URL" do
      event = build(:event, videoconference_url: nil).decorate
      expect(event.videoconference_room).to be_nil
    end

    it "returns nil for an invalid URL" do
      event = build(:event, videoconference_url: "not a url").decorate
      expect(event.videoconference_room).to be_nil
    end
  end

  describe "#multi_day?" do
    it "is true when start and end fall on different days" do
      event = build(:event, start_date: Time.zone.local(2026, 7, 23, 9), end_date: Time.zone.local(2026, 7, 24, 16)).decorate
      expect(event.multi_day?).to be(true)
    end

    it "is false for a same-day event" do
      event = build(:event, start_date: Time.zone.local(2026, 8, 12, 9), end_date: Time.zone.local(2026, 8, 12, 12)).decorate
      expect(event.multi_day?).to be(false)
    end

    it "is false when there is no end date" do
      event = build(:event, start_date: Time.zone.local(2026, 8, 12, 9), end_date: nil).decorate
      expect(event.multi_day?).to be(false)
    end
  end

  describe "#profile_card_title" do
    it "puts the event dates and time on one line, escaping the title" do
      event = build(:event, title: "Art <b>Day</b>", start_date: Time.zone.local(2026, 6, 11, 9), end_date: Time.zone.local(2026, 6, 12, 17)).decorate
      html = event.profile_card_title

      expect(html).to include("Art &lt;b&gt;Day&lt;/b&gt;")
      expect(html).to include("Jun 11-12, 2026 · #{event.compact_times}")
      expect(html).not_to include("TIME:", "Thu")
    end
  end

  describe "#compact_times" do
    def hours(from, to)
      build(:event, start_date: Time.zone.local(2026, 6, 11, *from), end_date: Time.zone.local(2026, 6, 12, *to)).decorate.compact_times
    end

    it "drops the start's am/pm when the end carries it" do
      expect(hours([ 9 ], [ 16, 30 ])).to eq("9–4:30 pm #{Time.zone.local(2026, 6, 11).strftime('%Z')}")
    end

    it "keeps the start's am/pm when the hours run past midnight" do
      expect(hours([ 22 ], [ 1 ])).to start_with("10 pm–1 am")
    end

    it "shows one time when start and end match" do
      expect(hours([ 9 ], [ 9 ])).to start_with("9 am ")
    end
  end

  describe "#date_range" do
    it "shows a single weekday-prefixed date when there is no end date" do
      event = build(:event, start_date: Time.zone.local(2026, 6, 11, 12), end_date: nil).decorate
      expect(event.date_range).to eq("Thu, Jun 11, 2026")
    end

    it "shows a single date when start and end fall on the same day" do
      event = build(:event, start_date: Time.zone.local(2026, 6, 11, 9), end_date: Time.zone.local(2026, 6, 11, 17)).decorate
      expect(event.date_range).to eq("Thu, Jun 11, 2026")
    end

    it "collapses month and year for a same-month range" do
      event = build(:event, start_date: Time.zone.local(2026, 6, 11, 9), end_date: Time.zone.local(2026, 6, 13, 17)).decorate
      expect(event.date_range).to eq("Thu-Sat, Jun 11-13, 2026")
    end

    it "collapses only the year for a same-year, cross-month range" do
      event = build(:event, start_date: Time.zone.local(2026, 6, 30, 9), end_date: Time.zone.local(2026, 7, 2, 17)).decorate
      expect(event.date_range).to eq("Tue, Jun 30 - Thu, Jul 2, 2026")
    end

    it "shows both years for a cross-year range" do
      event = build(:event, start_date: Time.zone.local(2025, 12, 31, 9), end_date: Time.zone.local(2026, 1, 2, 17)).decorate
      expect(event.date_range).to eq("Wed, Dec 31, 2025 - Fri, Jan 2, 2026")
    end
  end

  describe "#short_date_range" do
    it "shows a single date without a weekday when there is no end date" do
      event = build(:event, start_date: Time.zone.local(2026, 6, 11, 12), end_date: nil).decorate
      expect(event.short_date_range).to eq("Jun 11, 2026")
    end

    it "shows a single date when start and end fall on the same day" do
      event = build(:event, start_date: Time.zone.local(2026, 6, 11, 9), end_date: Time.zone.local(2026, 6, 11, 17)).decorate
      expect(event.short_date_range).to eq("Jun 11, 2026")
    end

    it "collapses month and year for a same-month range" do
      event = build(:event, start_date: Time.zone.local(2026, 9, 20, 9), end_date: Time.zone.local(2026, 9, 21, 17)).decorate
      expect(event.short_date_range).to eq("Sep 20-21, 2026")
    end

    it "collapses only the year for a same-year, cross-month range" do
      event = build(:event, start_date: Time.zone.local(2026, 6, 30, 9), end_date: Time.zone.local(2026, 7, 2, 17)).decorate
      expect(event.short_date_range).to eq("Jun 30 - Jul 2, 2026")
    end

    it "shows both years for a cross-year range" do
      event = build(:event, start_date: Time.zone.local(2025, 12, 31, 9), end_date: Time.zone.local(2026, 1, 2, 17)).decorate
      expect(event.short_date_range).to eq("Dec 31, 2025 - Jan 2, 2026")
    end
  end

  describe "#labelled_cost" do
    it "returns nil when cost_cents is nil" do
      event = build(:event, cost_cents: nil).decorate
      expect(event.labelled_cost).to be_nil
    end

    it "returns 'Free event' when cost_cents is 0" do
      event = build(:event, cost_cents: 0).decorate
      expect(event.labelled_cost).to eq("Free event")
    end

    it "returns whole dollars without decimals" do
      event = build(:event, cost_cents: 2500).decorate
      expect(event.labelled_cost).to eq("Cost: $25")
    end

    it "returns dollars with two decimal places when there are cents" do
      event = build(:event, cost_cents: 2550).decorate
      expect(event.labelled_cost).to eq("Cost: $25.50")
    end

    it "zero-pads single-digit cents" do
      event = build(:event, cost_cents: 2505).decorate
      expect(event.labelled_cost).to eq("Cost: $25.05")
    end

    it "adds a thousands separator for large amounts" do
      event = build(:event, cost_cents: 150_000).decorate
      expect(event.labelled_cost).to eq("Cost: $1,500")
    end

    it "shows the net cost when a discount is applied" do
      event = build(:event, cost_cents: 10_000).decorate
      expect(event.labelled_cost(discount_cents: 2500)).to eq("Cost: $75")
    end

    it "shows $0 when the discount covers the whole cost" do
      event = build(:event, cost_cents: 10_000).decorate
      expect(event.labelled_cost(discount_cents: 10_000)).to eq("Cost: $0")
    end

    it "floors the net cost at $0 when the discount exceeds the cost" do
      event = build(:event, cost_cents: 5_000).decorate
      expect(event.labelled_cost(discount_cents: 10_000)).to eq("Cost: $0")
    end
  end

  describe "#calendar_links" do
    it "falls back to rhino_description plain text when short_description is blank" do
      event = create(:event)
      event.update!(rhino_description: "<div>Join us for healing through art</div>")
      decorated = event.decorate

      html = decorated.calendar_links
      doc = Nokogiri::HTML.fragment(html)
      links = doc.css("a")

      desc_encoded = ERB::Util.url_encode("Join us for healing through art")

      google = links.find { |a| a.text == "Google" }
      expect(google["href"]).to include("details=#{desc_encoded}")

      apple = links.find { |a| a.text == "Apple" }
      expect(apple["href"]).to include("DESCRIPTION:Join us for healing through art")

      outlook = links.find { |a| a.text == "Outlook" }
      expect(outlook["href"]).to include("body=#{desc_encoded}")

      office365 = links.find { |a| a.text == "Office 365" }
      expect(office365["href"]).to include("body=#{desc_encoded}")

      yahoo = links.find { |a| a.text == "Yahoo" }
      expect(yahoo["href"]).to include("desc=#{desc_encoded}")
    end

    it "uses short_description over rhino_description when present" do
      event = create(:event, short_description: "Bring a friend!")
      event.update!(rhino_description: "<div>Join us for healing through art</div>")
      decorated = event.decorate

      doc = Nokogiri::HTML.fragment(decorated.calendar_links)
      links = doc.css("a")

      desc_encoded = ERB::Util.url_encode("Bring a friend!")

      google = links.find { |a| a.text == "Google" }
      expect(google["href"]).to include("details=#{desc_encoded}")
      expect(google["href"]).not_to include(ERB::Util.url_encode("healing through art"))

      apple = links.find { |a| a.text == "Apple" }
      expect(apple["href"]).to include("DESCRIPTION:Bring a friend!")
    end

    it "embeds the join link, meeting ID, and passcode once the details are visible" do
      event = create(:event,
                      start_date: 6.days.from_now, end_date: 6.days.from_now + 2.hours,
                      videoconference_url: "https://awbw.zoom.us/j/88285411273",
                      videoconference_passcode: "secret123")
      create(:registration_ticket_callout, event: event,
                                            builtin_key: "videoconference",
                                            display_from: 1.day.ago)

      doc = Nokogiri::HTML.fragment(event.reload.decorate.calendar_links)
      apple = doc.css("a").find { |a| a.text == "Apple" }

      expect(apple["href"]).to include("Join on Zoom: https://awbw.zoom.us/j/88285411273")
      expect(apple["href"]).to include("Meeting ID: 882 8541 1273")
      expect(apple["href"]).to include("Passcode: secret123")
    end

    it "omits the join link from every calendar link when details are gated for the registrant (payment gate)" do
      # Within the date window (details would otherwise be visible), but the
      # caller passes false — the per-registration payment gate hasn't opened.
      event = create(:event,
                      start_date: 3.days.from_now, end_date: 3.days.from_now + 2.hours,
                      videoconference_url: "https://awbw.zoom.us/j/88285411273",
                      videoconference_passcode: "secret123")
      decorated = event.decorate

      doc = Nokogiri::HTML.fragment(decorated.calendar_links(show_videoconference_details: false))
      hrefs = doc.css("a").map { |a| a["href"] }

      hrefs.each do |href|
        expect(href).not_to include("88285411273")
        expect(href).not_to include("secret123")
        expect(href).not_to include("awbw.zoom.us")
      end
    end

    it "does not leak a join link in any calendar link when the event has no videoconference URL" do
      event = create(:event,
                      start_date: 3.days.from_now, end_date: 3.days.from_now + 2.hours,
                      videoconference_url: nil)
      decorated = event.decorate

      doc = Nokogiri::HTML.fragment(decorated.calendar_links)
      hrefs = doc.css("a").map { |a| a["href"] }

      expect(hrefs.size).to eq(5)
      hrefs.each do |href|
        expect(href).not_to include("Join on")
        expect(href).not_to include("Meeting ID")
        expect(href).not_to include("zoom.us")
      end
    end

    describe "the pending re-add note (join link present but gated)" do
      it "embeds a dated note telling the viewer to re-add the event once the link unlocks" do
        event = create(:event,
                        start_date: 30.days.from_now, end_date: 30.days.from_now + 2.hours,
                        videoconference_url: "https://awbw.zoom.us/j/88285411273")
        create(:registration_ticket_callout, event: event, builtin_key: "videoconference",
                                              display_from: 23.days.from_now)
        event.reload
        reveal = DripDate.label(event.videoconference_details_available_from)

        apple = Nokogiri::HTML.fragment(event.decorate.calendar_links).css("a").find { |a| a.text == "Apple" }

        expect(apple["href"]).to include("The videoconference join link isn't in this calendar entry yet")
        expect(apple["href"]).to include("Re-download it from the Portal on #{reveal} to include it")
        expect(apple["href"]).not_to include("88285411273")
      end

      it "appends the viewer's personalized re-download URL to the gated calendar entry" do
        event = create(:event,
                        start_date: 30.days.from_now, end_date: 30.days.from_now + 2.hours,
                        videoconference_url: "https://awbw.zoom.us/j/88285411273")
        create(:registration_ticket_callout, event: event, builtin_key: "videoconference",
                                              display_from: 23.days.from_now)

        apple = Nokogiri::HTML.fragment(
          event.reload.decorate.calendar_links(re_add_url: "https://portal.example/registration/abc/ticket")
        ).css("a").find { |a| a.text == "Apple" }

        expect(apple["href"]).to include("Re-download it from the Portal")
        expect(apple["href"]).to include("https://portal.example/registration/abc/ticket")
      end

      it "uses a generic note when neither payment nor a drip date can be named" do
        event = create(:event,
                        start_date: 3.days.from_now, end_date: 3.days.from_now + 2.hours,
                        videoconference_url: "https://awbw.zoom.us/j/88285411273")

        apple = Nokogiri::HTML.fragment(event.decorate.calendar_links(show_videoconference_details: false))
                  .css("a").find { |a| a.text == "Apple" }

        expect(apple["href"]).to include("Re-download it from the Portal once the link is available to include it")
      end

      it "names only payment — not a passed drip date — when both gates were set but the date has passed" do
        # A drip date exists but is already in the past (date gate satisfied),
        # leaving payment as the only remaining blocker.
        event = create(:event,
                        start_date: 3.days.from_now, end_date: 3.days.from_now + 2.hours,
                        videoconference_url: "https://awbw.zoom.us/j/88285411273")
        create(:registration_ticket_callout, event: event, builtin_key: "videoconference",
                                              display_from: 1.day.ago)
        event.reload
        past_date = event.videoconference_details_available_from.to_date.strftime("%B %-d, %Y")

        apple = Nokogiri::HTML.fragment(
          event.decorate.calendar_links(show_videoconference_details: false, payment_pending: true)
        ).css("a").find { |a| a.text == "Apple" }

        expect(apple["href"]).to include("Re-download it from the Portal once your payment is on file to include it")
        expect(apple["href"]).not_to include(past_date)
        expect(apple["href"]).not_to include("unlocks on")
      end

      it "names both conditions when payment and the drip date are pending" do
        event = create(:event,
                        start_date: 30.days.from_now, end_date: 30.days.from_now + 2.hours,
                        videoconference_url: "https://awbw.zoom.us/j/88285411273")
        create(:registration_ticket_callout, event: event, builtin_key: "videoconference",
                                              display_from: 23.days.from_now)
        event.reload
        reveal = DripDate.label(event.videoconference_details_available_from)

        apple = Nokogiri::HTML.fragment(
          event.decorate.calendar_links(show_videoconference_details: false, payment_pending: true)
        ).css("a").find { |a| a.text == "Apple" }

        expect(apple["href"]).to include("once your payment is on file and the link unlocks on #{reveal} to include it")
      end

      it "drops the note once the details are visible — the real join link takes its place" do
        event = create(:event,
                        start_date: 30.days.from_now, end_date: 30.days.from_now + 2.hours,
                        videoconference_url: "https://awbw.zoom.us/j/88285411273")
        create(:registration_ticket_callout, event: event, builtin_key: "videoconference",
                                              display_from: 1.day.ago)

        apple = Nokogiri::HTML.fragment(event.reload.decorate.calendar_links).css("a").find { |a| a.text == "Apple" }

        expect(apple["href"]).to include("Join on Zoom: https://awbw.zoom.us/j/88285411273")
        expect(apple["href"]).not_to include("Re-download it from the Portal")
      end

      it "adds no note when the event has no videoconference URL, even while gated" do
        event = create(:event,
                        start_date: 30.days.from_now, end_date: 30.days.from_now + 2.hours,
                        videoconference_url: nil)
        create(:registration_ticket_callout, event: event, builtin_key: "videoconference",
                                              display_from: 23.days.from_now)

        hrefs = Nokogiri::HTML.fragment(event.reload.decorate.calendar_links).css("a").map { |a| a["href"] }
        hrefs.each { |href| expect(href).not_to include("Re-download it from the Portal") }
      end

      it "links the re-download phrase to the given Portal URL in the HTML note" do
        event = create(:event,
                        start_date: 30.days.from_now, end_date: 30.days.from_now + 2.hours,
                        videoconference_url: "https://awbw.zoom.us/j/88285411273")
        create(:registration_ticket_callout, event: event, builtin_key: "videoconference",
                                              display_from: 23.days.from_now)
        event.reload
        reveal = DripDate.label(event.videoconference_details_available_from)

        doc = Nokogiri::HTML.fragment(event.decorate.videoconference_calendar_pending_note_html("/registration/abc/ticket"))
        link = doc.at_css("a")

        expect(link.text).to eq("Re-download it from the Portal")
        expect(link["href"]).to eq("/registration/abc/ticket")
        expect(doc.text).to include("on #{reveal} to include it")
      end
    end

    # The reveal date is the admin-editable drip date (display_from) on the
    # built-in videoconference callout. These drive that gate directly.
    context "with a materialized videoconference callout (admin drip date gate)" do
      def zoom_details_visible_in_all_links?(decorated)
        hrefs = Nokogiri::HTML.fragment(decorated.calendar_links).css("a").map { |a| a["href"] }
        hrefs.all? { |href| href.include?("88285411273") }
      end

      it "embeds the join link in every calendar link once the drip date has passed, even months out" do
        event = create(:event,
                        start_date: 90.days.from_now, end_date: 90.days.from_now + 2.hours,
                        videoconference_url: "https://awbw.zoom.us/j/88285411273",
                        videoconference_passcode: "secret123")
        create(:registration_ticket_callout, event: event,
                                              builtin_key: "videoconference",
                                              display_from: 1.day.ago)

        expect(zoom_details_visible_in_all_links?(event.reload.decorate)).to be(true)
      end

      it "omits the join link from every calendar link while the drip date is still in the future, even days out" do
        # Close to the start (3 days out) but the drip date hasn't arrived, so
        # the details must stay withheld regardless of proximity.
        event = create(:event,
                        start_date: 3.days.from_now, end_date: 3.days.from_now + 2.hours,
                        videoconference_url: "https://awbw.zoom.us/j/88285411273",
                        videoconference_passcode: "secret123")
        create(:registration_ticket_callout, event: event,
                                              builtin_key: "videoconference",
                                              display_from: 1.day.from_now)

        hrefs = Nokogiri::HTML.fragment(event.reload.decorate.calendar_links).css("a").map { |a| a["href"] }
        # Guard against a change that only wires the gate into some providers:
        # the join link and passcode must be absent from all of them.
        hrefs.each do |href|
          expect(href).not_to include("88285411273")
          expect(href).not_to include("secret123")
          expect(href).not_to include("awbw.zoom.us")
        end
      end

      it "embeds the join link immediately when the drip date is blank (no gate), even months out" do
        event = create(:event,
                        start_date: 90.days.from_now, end_date: 90.days.from_now + 2.hours,
                        videoconference_url: "https://awbw.zoom.us/j/88285411273",
                        videoconference_passcode: "secret123")
        create(:registration_ticket_callout, event: event,
                                              builtin_key: "videoconference",
                                              display_from: nil)

        expect(zoom_details_visible_in_all_links?(event.reload.decorate)).to be(true)
      end
    end
  end

  describe "#ce_payment_due_deadline_display" do
    it "renders the deadline with the time and zone, e.g. '9:00 AM PDT on July 22, 2026'" do
      deadline = Time.zone.local(2026, 7, 22, 9, 0)
      event = build(:event, ce_payment_due_deadline: deadline).decorate
      tz = deadline.strftime("%Z")
      expect(event.ce_payment_due_deadline_display).to eq("9:00 AM #{tz} on July 22, 2026")
    end

    it "is nil when no deadline is set" do
      event = build(:event, ce_payment_due_deadline: nil).decorate
      expect(event.ce_payment_due_deadline_display).to be_nil
    end
  end

  describe "#payment_due_deadline_display" do
    it "renders the deadline with the time and zone, e.g. '5:00 PM PDT on April 9, 2026'" do
      deadline = Time.zone.local(2026, 4, 9, 17, 0)
      event = build(:event, payment_due_deadline: deadline).decorate
      tz = deadline.strftime("%Z")
      expect(event.payment_due_deadline_display).to eq("5:00 PM #{tz} on April 9, 2026")
    end

    it "is nil when no deadline is set" do
      event = build(:event, payment_due_deadline: nil).decorate
      expect(event.payment_due_deadline_display).to be_nil
    end
  end

  describe "#completion_deadline_display" do
    # Date-only, so no time or zone — unlike the two payment deadlines above.
    it "renders the deadline as a plain date, e.g. 'August 30, 2026'" do
      event = build(:event, completion_deadline: Date.new(2026, 8, 30)).decorate
      expect(event.completion_deadline_display).to eq("August 30, 2026")
    end

    it "is nil when no deadline is set" do
      event = build(:event, completion_deadline: nil).decorate
      expect(event.completion_deadline_display).to be_nil
    end
  end

  describe "#times" do
    it "shows a multi-day event as a date range with a single daily time range" do
      event = build(:event, start_date: Time.zone.local(2026, 4, 21, 9), end_date: Time.zone.local(2026, 4, 23, 16, 30)).decorate
      tz = Time.zone.local(2026, 4, 21, 9).strftime("%Z")
      expect(event.times(display_day: true, display_date: true)).to eq("Tue-Thu, Apr 21-23 @ 9 am - 4:30 pm #{tz}")
    end

    it "shows a cross-month multi-day event with both months" do
      event = build(:event, start_date: Time.zone.local(2026, 4, 30, 9), end_date: Time.zone.local(2026, 5, 2, 16, 30)).decorate
      tz = Time.zone.local(2026, 4, 30, 9).strftime("%Z")
      expect(event.times(display_day: true, display_date: true)).to eq("Thu-Sat, Apr 30 - May 2 @ 9 am - 4:30 pm #{tz}")
    end
  end

  describe "#card_datetime" do
    it "splits a same-day event into a date line and a time line with the zone" do
      event = build(:event, start_date: Time.zone.local(2026, 9, 9, 18, 32), end_date: Time.zone.local(2026, 9, 9, 22, 32)).decorate
      tz = Time.zone.local(2026, 9, 9, 18, 32).strftime("%Z")
      expect(event.card_datetime).to eq(date: "Wed, Sep 9", time: "6:32 - 10:32 pm #{tz}")
    end

    it "hides the minutes on a whole-hour time" do
      event = build(:event, start_date: Time.zone.local(2026, 9, 9, 11), end_date: Time.zone.local(2026, 9, 9, 12)).decorate
      tz = Time.zone.local(2026, 9, 9, 11).strftime("%Z")
      expect(event.card_datetime).to eq(date: "Wed, Sep 9", time: "11 am - 12 pm #{tz}")
    end

    it "puts the day/date range on one line and the daily time range on the other for a multi-day event" do
      event = build(:event, start_date: Time.zone.local(2026, 11, 5, 9), end_date: Time.zone.local(2026, 11, 6, 16, 30)).decorate
      tz = Time.zone.local(2026, 11, 5, 9).strftime("%Z")
      expect(event.card_datetime).to eq(date: "Thu-Fri, Nov 5-6", time: "9 am - 4:30 pm #{tz}")
    end
  end
end
