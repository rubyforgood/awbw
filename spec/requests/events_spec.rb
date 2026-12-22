require "rails_helper"

RSpec.describe "Events", type: :request do
  let(:user)  { create(:user, :member) }
  let(:admin) { create(:user, :admin) }
  let(:event) { create(:event) }

  # Makes the event CE-eligible (offers a positive number of CE hours), which
  # gates every CE column/filter/export.
  def offer_ce!(target_event)
    target_event.update!(ce_hours_offered: 6)
    target_event
  end

  def query_count
    count = 0
    counter = ->(_name, _start, _finish, _id, payload) { count += 1 unless payload[:name].to_s.match?(/SCHEMA|TRANSACTION/) }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { yield }
    count
  end

  # A registrant carrying every column the CSV exports read per row: a phone, a
  # partly paid CE registration, and the allocations behind the money cells.
  def add_ce_registrant(target_event)
    registration = create(:event_registration, event: target_event, registrant: create(:person), status: "registered")
    ce = create(:continuing_education_registration, event_registration: registration, cost_cents: 5_000)
    create(:allocation, source: create(:payment, amount_cents: 2_000, amount_cents_remaining: 2_000),
                        allocatable: ce, amount: 2_000)
    ContactMethod.create!(contactable: registration.registrant, kind: "phone", value: "555-0100")
    registration
  end

  let(:valid_params) do
    {
      event: {
        title: "Sample title",
        description: "Sample description",
        start_date: 1.day.from_now,
        end_date: 2.days.from_now,
        registration_close_date: 3.days.ago,
        published: true
      }
    }
  end

  let(:invalid_params) do
    { event: { title: "" } }
  end

  describe "GET /index" do
    it "is successful for signed in user" do
      sign_in user
      get events_path
      expect(response).to have_http_status(:ok)
    end

    it "notes that only the past 12 months of ended events are shown" do
      get events_path
      expect(response.body).to include("Showing events from the past 12 months.")
    end

    context "as an admin with unpublished and long-past events" do
      let!(:current_event) do
        create(:event, :published, title: "Current workshop",
          start_date: 5.days.from_now, end_date: 6.days.from_now)
      end
      let!(:draft_event) { create(:event, :unpublished, title: "Draft workshop") }
      let!(:old_event) do
        create(:event, :published, title: "Old workshop",
          start_date: 14.months.ago, end_date: 14.months.ago + 1.day)
      end

      before do
        sign_in admin
        get events_path
      end

      it "shows a Dashboard button with a quiet Register myself link under it" do
        card = Nokogiri::HTML(response.body).at_css("##{ActionView::RecordIdentifier.dom_id(current_event, :card)}")
        register = card.css("a, button, input[type=submit]").find { |el| (el.text.presence || el["value"]).to_s.strip == "Register myself" }
        expect(card.to_html).to include(dashboard_event_path(current_event))
        expect(register["class"]).to include("border-transparent", "hover:bg-accent")
      end

      it "shows current published events as cards" do
        expect(response.body).to include(ActionView::RecordIdentifier.dom_id(current_event, :card))
      end

      it "lists unpublished and long-ended events instead of carding them" do
        expect(response.body).to include("Drafts and events over 12 months old")
        expect(response.body).not_to include(ActionView::RecordIdentifier.dom_id(draft_event, :card))
        expect(response.body).not_to include(ActionView::RecordIdentifier.dom_id(old_event, :card))
        expect(response.body).to include("Draft workshop")
        expect(response.body).to include("Old workshop")
      end
    end

    context "as an admin with registrants left Registered after their event ended" do
      let!(:recent_event) { create(:event, :published, start_date: 5.days.ago, end_date: 4.days.ago) }
      let!(:old_event) { create(:event, :published, start_date: 3.months.ago, end_date: 3.months.ago + 1.day) }
      let!(:upcoming_event) { create(:event, :published, start_date: 5.days.from_now, end_date: 6.days.from_now) }

      before do
        2.times { create(:event_registration, event: recent_event, status: "registered") }
        create(:event_registration, event: recent_event, status: "attended")
        create(:event_registration, event: recent_event, status: "incomplete_attendance")
        create(:event_registration, event: old_event, status: "registered")
        create(:event_registration, event: upcoming_event, status: "registered")
        sign_in admin
        get events_path
      end

      it "flags them on ended event cards and past-event rows, linked to the Registered filter" do
        page = Capybara.string(response.body)
        expect(page).to have_link("3 to fix", href: registrants_event_path(recent_event, attendance_status: "to_fix"))
        expect(page).to have_link("1 to fix", href: registrants_event_path(old_event, attendance_status: "to_fix"))
      end

      it "doesn't flag an upcoming event" do
        expect(response.body).not_to include(registrants_event_path(upcoming_event, attendance_status: "to_fix"))
      end
    end

    context "as a non-admin" do
      let!(:current_event) do
        create(:event, :published, :publicly_visible, title: "Public workshop",
          start_date: 5.days.from_now, end_date: 6.days.from_now)
      end

      it "never shows the drafts and past events list" do
        sign_in user
        get events_path
        expect(response.body).not_to include("Drafts and events over 12 months old")
      end

      it "never shows the to-fix chip" do
        ended = create(:event, :published, :publicly_visible, start_date: 5.days.ago, end_date: 4.days.ago)
        create(:event_registration, event: ended, status: "registered")

        sign_in user
        get events_path

        expect(response.body).not_to include("to fix")
      end

      it "shows signed-in users recently ended events they didn't register for" do
        ended_event = create(:event, :published, :ended, title: "Recently ended workshop")
        sign_in user
        get events_path
        expect(response.body).to include(ActionView::RecordIdentifier.dom_id(ended_event, :card))
        expect(response.body).not_to include(new_event_public_registration_path(ended_event))
      end

      it "shows guests recently ended publicly visible events" do
        ended_event = create(:event, :published, :ended, :publicly_visible)
        get events_path
        expect(response.body).to include(ActionView::RecordIdentifier.dom_id(ended_event, :card))
      end

      it "shows upcoming events whose registration has closed, marked closed" do
        closed_event = create(:event, :published, start_date: 3.days.from_now, end_date: 4.days.from_now,
          registration_close_date: 1.day.ago)
        sign_in user
        get events_path
        expect(response.body).to include(ActionView::RecordIdentifier.dom_id(closed_event, :card))
        expect(response.body).to include("Registration closed")
      end

      it "still says Registration closed under View ticket" do
        registrant = create(:user, :member, :with_person)
        closed_event = create(:event, :published, start_date: 3.days.from_now, end_date: 4.days.from_now,
          registration_close_date: 1.day.ago)
        create(:event_registration, event: closed_event, registrant: registrant.person, status: "registered")
        sign_in registrant
        get events_path
        card = Nokogiri::HTML(response.body).at_css("##{ActionView::RecordIdentifier.dom_id(closed_event, :card)}")
        expect(card.text).to include("View ticket", "Registration closed")
      end

      it "hides events that ended over 12 months ago" do
        old_event = create(:event, :published, :publicly_visible,
          start_date: 14.months.ago, end_date: 14.months.ago + 1.day, registration_close_date: 14.months.ago)
        sign_in user
        get events_path
        expect(response.body).not_to include(ActionView::RecordIdentifier.dom_id(old_event, :card))
      end

      it "keeps a registered, ended card grey" do
        registrant = create(:user, :member, :with_person)
        ended_event = create(:event, :published, start_date: 2.weeks.ago, end_date: 2.weeks.ago + 1.day)
        create(:event_registration, event: ended_event, registrant: registrant.person, status: "registered")
        sign_in registrant
        get events_path
        card = Nokogiri::HTML(response.body).at_css("##{ActionView::RecordIdentifier.dom_id(ended_event, :card)}")
        expect(card["class"]).to include("bg-gray-100")
        expect(card["class"]).not_to include("admin-only")
      end
    end

    context "when user time_zone is set" do
      # 19:00 UTC = 12:00 noon PT = 15:00 (3 pm) ET (June 15, 2031 with DST)
      let(:utc_start) { Time.utc(2031, 6, 15, 19, 0, 0) }
      let(:utc_end)   { Time.utc(2031, 6, 15, 20, 0, 0) }
      let!(:event_with_fixed_times) do
        create(:event, :published,
          start_date: utc_start,
          end_date: utc_end,
          title: "Timezone test event")
      end

      it "displays start time in Pacific (PT) for user with time_zone PT" do
        user_pt = create(:user, :member)
        sign_in user_pt
        get event_url(event_with_fixed_times)
        expect(response).to be_successful
        # 19:00 UTC = 12:00 noon PT (styled format on show page)
        expect(response.body).to include("June 15, 2031")
        expect(response.body).to include("12 pm - 1 pm")
      end

      it "displays start time in Eastern for user with time_zone America/New_York" do
        user_et = create(:user, :member, time_zone: "Eastern Time (US & Canada)")
        sign_in user_et
        get event_url(event_with_fixed_times)

        expect(response).to be_successful
        # 19:00 UTC = 3:00 pm ET (styled format on show page)
        expect(response.body).to include("June 15, 2031")
        expect(response.body).to include("3 pm - 4 pm")
      end
    end
  end

  describe "GET /show" do
    context "when event has ended" do
      let(:ended_event) { create(:event, :published, :ended) }

      it "allows admin to view" do
        sign_in admin
        get event_path(ended_event)
        expect(response).to have_http_status(:ok)
      end

      it "allows a facilitator who didn't register to view" do
        sign_in create(:user, :facilitator, :member)
        get event_path(ended_event)
        expect(response).to have_http_status(:ok)
      end

      it "allows registered user to view" do
        user_with_person = create(:user, :member, :with_person)
        sign_in user_with_person
        create(:event_registration, event: ended_event, registrant: user_with_person.person, status: "registered")
        get event_path(ended_event)
        expect(response).to have_http_status(:ok)
      end

      it "shows an unregistered user the page without a register button" do
        sign_in user
        get event_path(ended_event)
        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Event ended")
        expect(response.body).not_to include(event_registrant_registration_path(event_id: ended_event.id))
        expect(response.body).not_to include(new_event_public_registration_path(ended_event))
      end

      [ "none", "centered" ].each do |template|
        it "hides the past registration close date on the #{template} template" do
          ended_event.update!(template: template, autoshow_registration_close: true)
          sign_in user
          get event_path(ended_event)
          expect(response.body).not_to include("Registration closes")
        end
      end

      it "shows a guest a publicly visible ended event" do
        ended_event.update!(publicly_visible: true)
        get event_path(ended_event)
        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Event ended")
      end

      it "shows a guest with a registration token the ticket button" do
        ended_event.update!(publicly_visible: true)
        registration = create(:event_registration, event: ended_event, status: "registered")
        get event_path(ended_event, reg: registration.slug)
        expect(response.body).to include(registration_ticket_path(registration.slug))
      end

      it "redirects a guest from an ended event that isn't publicly visible" do
        get event_path(ended_event)
        expect(response).to redirect_to(root_path)
      end
    end

    # The registration section passes the viewer's registration gate into
    # #calendar_links, so the join link only reaches the add-to-calendar entry
    # once the details are visible. A free event keeps payment access open so
    # these isolate the drip-date gate.
    context "add-to-calendar videoconference gating for a registered viewer" do
      let(:registrant) { create(:user, :member, :with_person) }
      let(:vc_event) do
        create(:event, :published, :publicly_visible, cost_cents: 0,
                       start_date: 6.days.from_now, end_date: 6.days.from_now + 2.hours,
                       videoconference_url: "https://awbw.zoom.us/j/88285411273",
                       videoconference_passcode: "secret123")
      end
      let!(:videoconference_callout) do
        create(:registration_ticket_callout, event: vc_event, builtin_key: "videoconference", display_from: 1.day.ago)
      end

      before do
        create(:event_registration, event: vc_event, registrant: registrant.person, status: "registered")
        sign_in registrant
      end

      it "embeds the join link in the add-to-calendar entry once the details are visible" do
        get event_path(vc_event)
        expect(response.body).to include("Join on Zoom: https://awbw.zoom.us/j/88285411273")
      end

      it "keeps the join link out of the add-to-calendar entry while the drip date is pending" do
        videoconference_callout.update!(display_from: 1.day.from_now)
        get event_path(vc_event)
        expect(response.body).not_to include("88285411273")
      end
    end

    context "videoconference details for a cancelled registrant" do
      let(:registrant) { create(:user, :member, :with_person) }
      let(:vc_event) do
        create(:event, :published, :publicly_visible, cost_cents: 0, autoshow_videoconference_link: true,
                       start_date: 10.minutes.from_now, end_date: 2.hours.from_now,
                       videoconference_url: "https://awbw.zoom.us/j/88285411273",
                       videoconference_passcode: "secret123")
      end
      let!(:registration) { create(:event_registration, event: vc_event, registrant: registrant.person, status: "cancelled") }

      it "shows no join link or calendar details when signed in" do
        sign_in registrant
        get event_path(vc_event)
        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include("88285411273")
        expect(response.body).not_to include("secret123")
      end

      it "shows no join link or calendar details via the ticket's reg link" do
        get event_path(vc_event, reg: registration.slug)
        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include("88285411273")
        expect(response.body).not_to include("secret123")
      end

      it "shows the join link once the registration is active again" do
        registration.update!(status: "registered")
        sign_in registrant
        get event_path(vc_event)
        expect(response.body).to include("88285411273")
      end
    end

    context "display templates" do
      let(:templated_event) { create(:event, :published, :publicly_visible, title: "Templated event") }

      it "renders every template without error" do
        sign_in admin
        Event::TEMPLATE_KEYS.each do |key|
          templated_event.update!(template: key)
          get event_path(templated_event)
          expect(response).to have_http_status(:ok), "template #{key} failed to render"
          expect(response.body).to include("Templated event")
        end
      end

      it "lets an editor preview an unsaved template via ?template" do
        sign_in admin
        templated_event.update!(template: "none")
        get event_path(templated_event, template: "hero")
        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Apply &amp; edit")
      end

      it "ignores ?template for a non-editor" do
        sign_in user
        get event_path(templated_event, template: "hero")
        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include("Apply &amp; edit")
      end

      it "shows no preview banner for an unknown ?template" do
        sign_in admin
        get event_path(templated_event, template: "bogus")
        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include("Apply &amp; edit")
      end
    end

    context "Pay for Others button styling across templates" do
      let(:cta_event) { create(:event, :published, :publicly_visible, title: "CTA event", cost_cents: 0) }
      let(:bulk_form) { create(:form) }

      before do
        EventForm.create!(event: cta_event, form: bulk_form, role: "bulk_payment")
        sign_in admin
      end

      def pay_for_others_classes(template)
        cta_event.update!(template: template)
        get event_path(cta_event)
        expect(response).to have_http_status(:ok), "template #{template} failed to render"
        link = Nokogiri::HTML(response.body).at_css("a[href='#{new_event_bulk_payment_path(cta_event)}']")
        expect(link).to be_present, "Pay for Others button missing on template #{template}"
        link["class"]
      end

      it "pairs it as an orange outline on the legacy none template" do
        classes = pay_for_others_classes("none")
        expect(classes).to include("border-2 border-accent text-accent hover:bg-accent hover:text-white")
      end

      it "pairs it as a navy-label gold outline on the branded light templates" do
        %w[centered editorial sidebar].each do |key|
          classes = pay_for_others_classes(key)
          expect(classes).to include("border-brand-yellow-400", "text-brand-navy-900", "whitespace-nowrap", "text-xl"), "template #{key}"
          expect(classes).not_to include("text-brand-yellow-400"), "template #{key} should keep the navy label, not the dark-background gold one"
        end
      end

      it "flips the label to gold on the navy hero so it stays visible on the dark background" do
        classes = pay_for_others_classes("hero")
        expect(classes).to include("text-brand-yellow-400", "hover:text-brand-navy-900")
      end

      it "stays a secondary outline (never the solid CTA) on every template" do
        Event::TEMPLATE_KEYS.each do |key|
          expect(pay_for_others_classes(key)).not_to include("shadow-brand-cta"), "template #{key} should stay a secondary outline"
        end
      end
    end
  end

  describe "GET /templates_gallery" do
    let!(:sample) { create(:event, :published, title: "Gallery sample") }

    it "renders the gallery of all templates for an admin" do
      sign_in admin
      get templates_gallery_events_path
      expect(response).to have_http_status(:ok)
      Event::TEMPLATES.each_value { |meta| expect(response.body).to include(meta[:label]) }
      expect(response.body).to include("Gallery sample")
    end

    it "previews the event named by event_id" do
      chosen = create(:event, :published, title: "Chosen event", start_date: 2.years.ago, end_date: 2.years.ago + 1.day)
      sign_in admin
      get templates_gallery_events_path(event_id: chosen.id)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Chosen event")
    end

    it "lets an event owner in, previewing their own event rather than someone else's" do
      create(:event, :published, title: "Owned event", created_by: user)
      sign_in user
      get templates_gallery_events_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Owned event")
      expect(response.body).not_to include("Gallery sample")
    end

    it "does not let an owner preview an event_id they do not own" do
      create(:event, :published, created_by: user)
      sign_in user
      get templates_gallery_events_path(event_id: sample.id)
      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include("Gallery sample")
    end

    it "forbids a non-admin without events" do
      sign_in user
      get templates_gallery_events_path
      expect(response).not_to have_http_status(:ok)
    end
  end

  describe "GET /revenue" do
    let!(:paid_training) { create(:event, title: "TAC 261", facilitator_training: true, cost_cents: 10_000, start_date: Date.new(2026, 5, 1)) }
    let!(:paid_webinar) { create(:event, title: "Paid webinar", facilitator_training: false, cost_cents: 5_000, start_date: Date.new(2025, 5, 1)) }
    let!(:older_training) { create(:event, title: "TAC 200", facilitator_training: true, cost_cents: 8_000, start_date: Date.new(2024, 5, 1)) }
    let!(:free_event) { create(:event, title: "Free open house", cost_cents: 0) }

    context "as admin" do
      it "lists every paid event grouped by year, with the chart" do
        sign_in admin
        get revenue_events_path
        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Event revenue")
        expect(response.body).to include("Revenue by year")
        expect(response.body).to include("Reg fees", "Registration fees", "CE fees", "Fees collected", "Net incl. scholarships")
        expect(response.body).to include("TAC 261")
        expect(response.body).to include("Paid webinar")
        expect(response.body).to include("2026", "2025", "2024")
        expect(response.body).not_to include("Free open house")
      end

      # Money KPIs count people's registrations, so they drill into the people index
      # rather than the raw registrations table. Each opts out of the attendees
      # index's attended/trainings defaults or it would show the wrong population.
      # The money lives on registrations, so these land on a registrations table
      # with payment columns — the same kind of destination as the per-registrant
      # breakdown rows lower down, rather than the attendees people-index.
      it "drills its money KPIs into the registrations index across events" do
        sign_in admin
        get revenue_events_path

        hrefs = Capybara.string(response.body).all("a[href^='#{event_registrations_path}?']").map { |a| a[:href] }

        expect(hrefs).to include(a_string_including("payment_status=unpaid"))
        expect(hrefs).to include(a_string_including("funder=external"))
        expect(response.body).not_to include("/events/attendees")
      end

      it "drills them into that event's Manage list when scoped to one event" do
        sign_in admin
        get revenue_events_path(event_id: paid_training.id)

        hrefs = Capybara.string(response.body).all("a[href^='#{registrants_event_path(paid_training)}?']").map { |a| a[:href] }
        expect(hrefs).to include(a_string_including("payment_status=unpaid"))
      end

      it "labels an event by its abbreviation when set, keeping the full title and month as a tooltip" do
        paid_training.update!(abbreviation: "TAC261", start_date: Time.zone.local(2026, 5, 15))
        sign_in admin
        get revenue_events_path
        expect(response.body).to include("TAC261")
        expect(Capybara.string(response.body)).to have_css("span[title='TAC 261 · May 2026']", text: "TAC261")
      end

      it "links each drillable revenue KPI to its filtered registrant list" do
        sign_in admin
        get revenue_events_path
        expect(response.body).to include("payment_status=paid")   # Registration fees
        expect(response.body).to include("payment_status=unpaid") # Outstanding
        expect(response.body).to include("funder=external")       # Scholarships (grant-funded)
        expect(response.body).to include("funder=awbw")           # Org subsidy
      end

      it "headlines registration fees on their own, apart from CE and scholarships" do
        registration = create(:event_registration, event: paid_training, status: "registered")
        create(:allocation, source: create(:payment, amount_cents: 4_000, amount_cents_remaining: 4_000),
                            allocatable: registration, amount: 4_000)
        ce = create(:continuing_education_registration, event_registration: registration, cost_cents: 1_500)
        create(:allocation, source: create(:payment, amount_cents: 1_500, amount_cents_remaining: 1_500),
                            allocatable: ce, amount: 1_500)

        sign_in admin
        get revenue_events_path(event_id: paid_training.id)

        page = Capybara.string(response.body)
        expect(page).to have_css("a", exact_text: "Reg fees $40 (no scholarships or CE)", normalize_ws: true)
        expect(page).to have_css("div", exact_text: "CE fees $15 (CE paid)", normalize_ws: true)
        expect(page).to have_css("div", exact_text: "Fees collected $55 (reg + CE paid)", normalize_ws: true)
      end

      it "expands a subtotal to the registrants behind it with their amounts" do
        registrant = create(:person, first_name: "Dana", last_name: "Rivers")
        registration = create(:event_registration, event: paid_training, registrant: registrant, status: "registered")
        create(:allocation, source: create(:payment, amount_cents: 4_000, amount_cents_remaining: 4_000),
                            allocatable: registration, amount: 4_000)

        sign_in admin
        get revenue_events_path

        expect(response.body).to include("Registration payments")
        expect(response.body).to include("Dana Rivers")
        expect(response.body).to include(CGI.escapeHTML(registrants_event_path(paid_training, registrant_ids: registrant.id)))
      end

      # The Event dropdown lists every (paid) event, so the report rows are
      # identified by their per-event dashboard link rather than the title.
      it "narrows to facilitator trainings by event type" do
        sign_in admin
        get revenue_events_path(event_type: "trainings")
        expect(response.body).to include(dashboard_event_path(paid_training))
        expect(response.body).not_to include(dashboard_event_path(paid_webinar))
      end

      it "narrows to non-trainings by event type" do
        sign_in admin
        get revenue_events_path(event_type: "other")
        expect(response.body).to include(dashboard_event_path(paid_webinar))
        expect(response.body).not_to include(dashboard_event_path(paid_training))
      end

      it "narrows to a single selected event" do
        sign_in admin
        get revenue_events_path(event_id: paid_training.id)
        expect(response.body).to include(dashboard_event_path(paid_training))
        expect(response.body).not_to include(dashboard_event_path(paid_webinar))
      end

      it "narrows to a single calendar year" do
        sign_in admin
        get revenue_events_path(time_period: "2025")
        expect(response.body).to include(dashboard_event_path(paid_webinar))
        expect(response.body).not_to include(dashboard_event_path(paid_training))
      end

      it "returns to the originating event's dashboard when arrived from it" do
        sign_in admin
        get revenue_events_path(return_to: "dashboard", event_id: paid_training.id)
        expect(response.body).to include(dashboard_event_path(paid_training))
        expect(response.body).to include("← Dashboard")
      end

      it "carries the reports origin and active filters back through the eyebrow" do
        sign_in admin
        get revenue_events_path(return_to: "events", event_type: "trainings", event_id: paid_training.id)
        expect(response.body).to include("← Reports")
        expect(response.body).to include(
          CGI.escapeHTML(reports_events_path(return_to: "events", event_type: "trainings", event_id: paid_training.id, period: "all_time"))
        )
      end
    end

    context "as non-admin" do
      it "redirects" do
        sign_in user
        get revenue_events_path
        expect(response).to redirect_to(root_path)
      end
    end
  end

  describe "GET /participation" do
    let!(:training_2026) { create(:event, title: "TAC 261", facilitator_training: true, start_date: Date.new(2026, 5, 1)) }
    let!(:webinar_2025) { create(:event, title: "Open webinar", facilitator_training: false, start_date: Date.new(2025, 5, 1)) }

    before do
      create(:event_registration, event: training_2026, status: "attended")
      create(:event_registration, event: training_2026, status: "no_show")
      create(:event_registration, event: webinar_2025, status: "attended")
    end

    context "as admin" do
      it "lists every event grouped by year by default" do
        sign_in admin
        get participation_events_path
        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Event participation")
        expect(response.body).to include("Attendance status by year")
        expect(response.body).to include("TAC 261")
        expect(response.body).to include("Open webinar")
        expect(response.body).to include("2026", "2025")
      end

      # The KPIs count people, so they drill into the people index rather than the
      # raw registrations table. Each has to opt out of the attendees index's
      # attended/trainings defaults or it would silently show the wrong population.
      it "drills its outcome KPIs into the attendees index, defaults opted out" do
        sign_in admin
        get participation_events_path

        hrefs = Capybara.string(response.body).all("a[href*='/events/attendees']").map { |a| a[:href] }

        # No show is the case the old registrations-index target existed for: the
        # attendees index used to exclude no-shows outright.
        no_show = hrefs.find { |href| href.include?("attendance_status=no_show") }
        expect(no_show).to be_present
        expect(no_show).to include("event_type=all", "return_to=participation")

        # "Registrations" counts every outcome, so it opts out of both defaults.
        expect(hrefs).to include(a_string_including("attendance_status=all", "event_type=all"))
        expect(response.body).not_to include(%(href="#{event_registrations_path}?))
      end

      it "flags registered and partial people to fix on each event, year and all-years row" do
        sign_in admin
        training_2026.update!(end_date: Date.new(2026, 5, 2))
        create(:event_registration, event: training_2026, status: "registered")
        create(:event_registration, event: training_2026, status: "incomplete_attendance")

        get participation_events_path(event_id: training_2026.id)

        page = Capybara.string(response.body)
        expect(page.all("[data-registered-cell]").map { |cell| cell.text.squish }).to eq([ "(1 to fix) 1" ] * 3)
        expect(page.all("[data-partial-cell]").map { |cell| cell.text.squish }).to eq([ "(1 to fix) 1" ] * 3)
        expect(page.find("[data-kpi='Partial']").text.squish).to include("1 (1 to fix)")
        expect(response.body).not_to include("data--cell")
      end

      it "shows transfers out and in under the total, with no separate Transfers box" do
        sign_in admin
        out = create(:event_registration, event: training_2026, status: "registered")
        out.update!(status: "transferred_out")
        2.times { create(:event_registration, event: training_2026, transferred_from_registration: create(:event_registration)) }
        training_2026.update!(end_date: Date.new(2026, 5, 2))

        get participation_events_path(event_id: training_2026.id)

        page = Capybara.string(response.body)
        expect(page).to have_no_css("[data-transfers-box]")
        expect(page.find("[data-transfers-key]")).to have_text("= transfers out and in")
        total = page.find("[data-kpi='Total registrations']")
        expect(total).to have_link(text: /Total registrations\s*5/, href: /attendance_status=all/)
        expect(total).to have_link("1 out", href: /attendance_status=transferred_out/)
        expect(total).to have_link("2 in", href: /attendance_status=transferred_in/)
        expect(page).to have_no_css("a a")
        expect(page.all("div", text: "Total registrations", exact_text: true).size).to eq(2)
        expect(page.find("[data-chart-key]")).to have_text("Every outcome can include people who transferred out or in")
        expect(page).to have_no_text("People attended", exact: true)
        registered = page.find("[data-kpi='Registered']")
        expect(registered).to have_link(text: /Registered\s*3\s*\(2 to fix\)/, href: /attendance_status=registered&/)
        expect(registered.text.squish).to include("1 out · 2 in")
        expect(registered).to have_no_link("1 out")
        expect(page).to have_no_text("Other", exact: true)
      end

      # The four angles on this population sit on the eyebrow's row, each carrying the
      # report's own filters so switching angle keeps the same events in scope.
      it "offers Details / Attendees / Scholarships / Timesheets carrying the filters" do
        sign_in admin
        get participation_events_path(event_id: training_2026.id, event_type: "trainings")

        nav = Capybara.string(response.body).find("nav[aria-label='Report views']")
        expect(nav).to have_text("Details")
        expect(nav).to have_link("Attendees")
        expect(nav).to have_link("Scholarships")
        expect(nav).to have_link("Timesheets", href: signins_events_path(event_id: training_2026.id, event_type: "trainings"))
        # Details is the current page, so it isn't a link.
        expect(nav).to have_no_link("Details")
      end

      context "report sub-nav" do
        it "renders on the attendees index with Attendees current" do
          sign_in admin
          get attendees_events_path

          nav = Capybara.string(response.body).find("nav[aria-label='Report views']")
          expect(nav).to have_link("Details")
          expect(nav).to have_link("Timesheets")
          expect(nav).to have_link("Scholarships")
          expect(nav).to have_no_link("Attendees")
        end

        it "renders on the scholarship report with Scholarships current" do
          sign_in admin
          get scholarships_events_path

          nav = Capybara.string(response.body).find("nav[aria-label='Report views']")
          expect(nav).to have_link("Details")
          expect(nav).to have_link("Attendees")
          expect(nav).to have_no_link("Scholarships")
        end

        it "renders on the program-status report with Program status current" do
          sign_in admin
          get program_statuses_events_path

          nav = Capybara.string(response.body).find("nav[aria-label='Report views']")
          expect(nav).to have_link("Details")
          expect(nav).to have_link("Scholarships")
          expect(nav).to have_no_link("Program status")
        end

        # Breakdowns is a panel on the attendees index, not a page, so it has no tab.
        it "has no Breakdowns tab" do
          sign_in admin
          get attendees_events_path(charts: "open")

          nav = Capybara.string(response.body).find("nav[aria-label='Report views']")
          expect(nav).to have_no_text("Breakdowns")
        end

        # The scholarship report's own filters have to survive a trip through the
        # other angles and back, or switching tab quietly rewrites the report.
        it "round-trips the scholarship report's funder and period filters" do
          sign_in admin
          funder = create(:organization)
          get scholarships_events_path(funder_sgid: funder.to_sgid.to_s, time_period: "2026")

          nav = Capybara.string(response.body).find("nav[aria-label='Report views']")
          details = nav.find_link("Details")[:href]
          expect(details).to include("funder_sgid", "time_period=2026")

          get details
          nav = Capybara.string(response.body).find("nav[aria-label='Report views']")
          expect(nav.find_link("Scholarships")[:href]).to include("funder_sgid", "time_period=2026")
        end
      end

      # Switching angle must not silently widen the population, so every filter that
      # is set travels with the tab — including the attendees index's own scholarship
      # and payment vocabulary, which the report pages don't read but shouldn't drop.
      it "carries the scholarship and other selected filters across the tabs" do
        sign_in admin
        get participation_events_path(event_type: "trainings", scholarship: "agreed",
          payment_status: "unpaid", funder: "external", search: "TAC")

        nav = Capybara.string(response.body).find("nav[aria-label='Report views']")
        %w[ Attendees Scholarships Timesheets ].each do |label|
          href = nav.find_link(label)[:href]
          expect(href).to include("scholarship=agreed", "payment_status=unpaid", "funder=external", "search=TAC")
        end
      end

      it "links each event row's numbers to that event's attendee lists, with nothing to expand" do
        sign_in admin
        create(:event_registration, event: training_2026, status: "registered").update!(status: "transferred_out")

        get participation_events_path(event_id: training_2026.id)

        row = Capybara.string(response.body).find("[data-event-row='#{training_2026.id}']")
        expect(row).to have_no_css("details")
        hrefs = row.all("a").map { |link| link[:href] }
        %w[ attended no_show registered all transferred_out ].each do |status|
          expect(hrefs).to include(a_string_including("event_id=#{training_2026.id}", "attendance_status=#{status}", "return_to=participation"))
        end
        expect(hrefs).not_to include(a_string_including("attendance_status=cancelled"))
      end

      it "links each event's title to its dashboard, with no separate dashboard or timesheet links" do
        sign_in admin
        get participation_events_path

        page = Capybara.string(response.body)
        expect(page).to have_link(training_2026.decorate.compact_label, href: dashboard_event_path(training_2026))
        expect(page).to have_link(webinar_2025.decorate.compact_label, href: dashboard_event_path(webinar_2025))
        expect(page.find_link(href: dashboard_event_path(training_2026))[:class]).to include("rounded-lg", "border")
        expect(page.find_link(href: dashboard_event_path(training_2026)).text.squish).to match(/\ATAC 261 \w{3}, \w{3} \d+, 2026/)
        expect(page).to have_no_link("Open event dashboard →")
        expect(page).to have_no_link(href: attendance_event_path(training_2026))
      end

      # The Event dropdown lists every event, so the report rows are identified by
      # their per-event dashboard link rather than the title.
      it "narrows to facilitator trainings by event type" do
        sign_in admin
        get participation_events_path(event_type: "trainings")
        expect(response.body).to include(dashboard_event_path(training_2026))
        expect(response.body).not_to include(dashboard_event_path(webinar_2025))
      end

      it "narrows to non-trainings by event type" do
        sign_in admin
        get participation_events_path(event_type: "other")
        expect(response.body).to include(dashboard_event_path(webinar_2025))
        expect(response.body).not_to include(dashboard_event_path(training_2026))
      end

      it "narrows to live vs on-demand trainings by event type" do
        sign_in admin
        on_demand_training = create(:event, title: "On-demand TAC", facilitator_training: true, on_demand: true, start_date: Date.new(2026, 7, 1))
        create(:event_registration, event: on_demand_training, status: "attended")

        get participation_events_path(event_type: "live")
        expect(response.body).to include(dashboard_event_path(training_2026))
        expect(response.body).not_to include(dashboard_event_path(on_demand_training))

        get participation_events_path(event_type: "on_demand")
        expect(response.body).to include(dashboard_event_path(on_demand_training))
        expect(response.body).not_to include(dashboard_event_path(training_2026))
      end

      it "narrows to a single selected event" do
        sign_in admin
        get participation_events_path(event_id: training_2026.id)
        expect(response.body).to include(dashboard_event_path(training_2026))
        expect(response.body).not_to include(dashboard_event_path(webinar_2025))
      end

      it "narrows to a single calendar year" do
        sign_in admin
        get participation_events_path(time_period: "2025")
        expect(response.body).to include(dashboard_event_path(webinar_2025))
        expect(response.body).not_to include(dashboard_event_path(training_2026))
      end

      it "carries the reports origin and active filters back through the eyebrow and the filter form" do
        sign_in admin
        get participation_events_path(return_to: "events", event_type: "trainings", event_id: training_2026.id)
        expect(response.body).to include("← Reports")
        expect(response.body).to include(
          CGI.escapeHTML(reports_events_path(return_to: "events", event_type: "trainings", event_id: training_2026.id, period: "all_time"))
        )
        expect(response.body).to match(/<input[^>]*name="return_to"[^>]*value="events"/)
      end

      it "returns to the organization profile when arriving from its program-status chips" do
        organization = create(:organization)
        sign_in admin
        get participation_events_path(event_id: training_2026.id, return_organization_id: organization.id, return_to: "organization")

        expect(response.body).to include("← Organization")
        expect(response.body).to include(CGI.escapeHTML(organization_path(organization, anchor: "program-status")))
        # The origin has to survive a filter change, or the eyebrow reverts.
        expect(response.body).to match(/<input[^>]*name="return_organization_id"[^>]*value="#{organization.id}"/)
      end

      it "returns to the organization edit form when arriving from its program-status chips" do
        organization = create(:organization)
        sign_in admin
        get participation_events_path(event_id: training_2026.id, return_organization_id: organization.id, return_to: "organization_edit")

        expect(response.body).to include("← Organization")
        expect(response.body).to include(CGI.escapeHTML(edit_organization_path(organization, anchor: "program-status")))
      end

      it "falls back to the reports eyebrow when the organization origin has no id" do
        sign_in admin
        get participation_events_path(return_to: "organization")

        expect(response.body).to include("← Reports")
        expect(response.body).not_to include("← Organization")
      end
    end

    context "as non-admin" do
      it "redirects" do
        sign_in user
        get participation_events_path
        expect(response).to redirect_to(root_path)
      end
    end
  end

  describe "GET /reports" do
    let!(:training) { create(:event, facilitator_training: true, cost_cents: 10_000, start_date: Date.current) }

    before { create(:event_registration, event: training, status: "attended") }

    context "as admin" do
      it "shows the revenue and participation summaries side by side" do
        sign_in admin
        get reports_events_path
        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Event reports")
        expect(response.body).to include("Revenue")
        expect(response.body).to include("Participation")
        expect(response.body).to match(/<h3[^>]*>Participation<\/h3>.*<h3[^>]*>Scholarships<\/h3>.*<h3[^>]*>Revenue<\/h3>/m)
        expect(response.body).to include("Attended")
        expect(response.body).to include("Active registrations")
        expect(response.body).to include("Scholarships awarded")
        expect(response.body).to include("fees + funded")
        expect(response.body).to include("discounts")
        expect(response.body).to match(/\d+ trainings/)
        expect(response.body).to match(/\d+ other/)
        # The trainings figure links into the cross-event training attendees index;
        # the other-events figure into the filtered registrants index.
        expect(response.body).to include(attendees_events_path)
        expect(response.body).to include("event_type=other", "attendance_status=attended")
        expect(response.body).to include(revenue_events_path, participation_events_path)
      end

      # Demographics stay next to the people they describe; the hub signposts them
      # rather than hosting them. ?charts=1 so the link doesn't land on a collapsed
      # panel.
      it "links to the cross-event breakdowns when unscoped" do
        sign_in admin
        get reports_events_path

        expect(response.body).to include("Breakdowns →")
        expect(response.body).to include(CGI.escapeHTML(attendees_events_path(charts: 1)))
      end

      it "links to that event's own breakdowns on the attendees index when scoped to one event" do
        sign_in admin
        get reports_events_path(event_id: training.id)

        # The scoped breakdowns link now lands on the attendees index (not the
        # roster), pre-filtered to the event with its charts panel open.
        expect(response.body).to include(attendees_events_path)
        expect(response.body).to include("event_id=#{training.id}", "charts=1")
        expect(response.body).not_to include(CGI.escapeHTML(roster_event_path(training, charts: 1)))
      end

      # The attendees index defaults its event-type filter to facilitator trainings,
      # so a hub scoped to an event of any other type has to pin that filter open —
      # otherwise the event is filtered out and the drill-in lands on an empty list.
      it "opens the attendees event-type filter when scoped to a non-training event" do
        webinar = create(:event, facilitator_training: false, start_date: Date.current)
        create(:event_registration, event: webinar, status: "attended")
        sign_in admin
        get reports_events_path(event_id: webinar.id)

        expect(response.body).to match(%r{/events/attendees\?[^"']*event_id=#{webinar.id}[^"']*event_type=all})
      end

      # Unscoped, the index's own "trainings" default is the population the hub
      # counted, so the link leaves the filter alone.
      it "leaves the attendees event-type filter alone when the hub is unscoped" do
        sign_in admin
        get reports_events_path

        expect(response.body).to include(
          CGI.escapeHTML(attendees_events_path(charts: 1, event_year: Date.current.year.to_s, return_to: "reports", anchor: "breakdowns"))
        )
      end

      # The index has no time_period vocabulary — it narrows by the event's calendar
      # year, the same translation the card's own figure links already do — so the
      # hub's period is converted rather than passed along to be silently dropped.
      it "translates the hub period into the attendees year filter" do
        sign_in admin
        get reports_events_path(period: "last_year")

        expect(response.body).to match(%r{/events/attendees\?charts=1[^"']*event_year=#{Date.current.year - 1}})
        expect(response.body).not_to match(%r{/events/attendees\?[^"']*time_period=})
      end

      it "leaves the attendees year filter open for an all-time hub" do
        sign_in admin
        get reports_events_path(period: "all_time")

        expect(response.body).to include(CGI.escapeHTML(attendees_events_path(charts: 1, return_to: "reports", anchor: "breakdowns")))
      end

      it "shows the scholarship summary card linking to its details and to the recipient attendees/breakdowns" do
        sign_in admin
        get reports_events_path
        expect(response.body).to include("Scholarships")
        expect(response.body).to include(scholarships_events_path)
        # Attendees and Breakdowns eyebrows land on the attendees index pre-filtered
        # to scholarship recipients, returning to the reports hub. (Rails serializes
        # query params alphabetically, so return_to precedes scholarship.)
        expect(response.body).to match(%r{/events/attendees\?[^"']*scholarship=yes})
        expect(response.body).to match(%r{/events/attendees\?[^"']*return_to=reports[^"']*scholarship=yes})
      end

      it "carries the active filters into the full report links" do
        sign_in admin
        get reports_events_path(period: "all_time", event_type: "trainings")
        expect(response.body).to include(CGI.escapeHTML(revenue_events_path(event_type: "trainings", time_period: "all_time")))
        expect(response.body).to include(CGI.escapeHTML(participation_events_path(event_type: "trainings", time_period: "all_time")))
      end

      it "toggles the summary figures to all time via the period select" do
        sign_in admin
        get reports_events_path(period: "all_time")
        expect(response).to have_http_status(:ok)
        expect(response.body).to include("All time")
        expect(response.body).to match(/<select[^>]*name="period"/)
      end

      it "returns to the admin home by default" do
        sign_in admin
        get reports_events_path
        expect(response.body).to include("← Admin home")
      end

      it "returns to the events index when arrived from it" do
        sign_in admin
        get reports_events_path(return_to: "events")
        expect(response.body).to include("← Events")
        expect(response.body).to include(events_path)
      end
    end

    context "as non-admin" do
      it "redirects" do
        sign_in user
        get reports_events_path
        expect(response).to redirect_to(root_path)
      end
    end
  end

  describe "GET /scholarships" do
    let!(:training) { create(:event, title: "TAC 261", abbreviation: "TAC261", facilitator_training: true, cost_cents: 10_000, start_date: Date.new(2026, 5, 1)) }
    let!(:on_demand) { create(:event, title: "Self-paced training", abbreviation: "OND100", facilitator_training: true, on_demand: true, start_date: Date.new(2026, 6, 1)) }
    let!(:webinar) { create(:event, title: "Paid webinar", facilitator_training: false, cost_cents: 5_000, start_date: Date.new(2026, 5, 1)) }

    context "as admin" do
      it "renders the report with only facilitator trainings" do
        sign_in admin
        get scholarships_events_path
        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Event scholarships")
        expect(response.body).to include("$ of scholarships", "# of scholarships", "Attended breakdown")
        expect(response.body).to include("TAC 261", "Self-paced training")
        expect(response.body).not_to include("Paid webinar")
      end

      # Two reasons to count on this report: the money stays with the event
      # whatever the attendance, but "trained" means a completed attendance. So an
      # incomplete one is reported beside the attended figure, never inside it, and
      # its scholarship still lands in the dollar columns.
      it "reports partial attendance beside the attended count, keeping its money" do
        partial = create(:person, first_name: "Pat", last_name: "Partial")
        reg = create(:event_registration, event: training, registrant: partial, status: "incomplete_attendance")
        create(:event_registration, event: training, registrant: create(:person), status: "attended")
        award = create(:scholarship, recipient: partial, amount_cents: 3_000, grant: nil)
        create(:allocation, source: award, allocatable: reg, amount: 3_000)

        sign_in admin
        get scholarships_events_path

        expect(response.body).to include("partial attendance, counted in the money but not as attended")
        expect(response.body).to include("$30")
      end

      context "event type checkboxes" do
        def headers_and_rows
          Nokogiri::HTML(response.body)
        end

        it "defaults to facilitator trainings, both checked" do
          sign_in admin
          get scholarships_events_path
          page = headers_and_rows
          checked = page.css("select#event_kinds option[selected]").map { |option| option["value"] }
          expect(checked).to contain_exactly("live", "on_demand")
          expect(response.body).to include("All facilitator trainings")
          expect(response.body).not_to include("Paid webinar")
        end

        it "narrows to the checked kinds" do
          sign_in admin
          get scholarships_events_path(event_kinds: [ "", "other" ])
          expect(response.body).to include("Paid webinar", "All events")
          expect(response.body).not_to include("TAC 261")
        end

        it "covers every event when submitted with nothing checked" do
          sign_in admin
          get scholarships_events_path(event_kinds: [ "" ])
          expect(response.body).to include("Paid webinar", "TAC 261", "Self-paced training")
        end

        it "carries the checked kinds into the registrations index links" do
          paid = create(:event_registration, event: webinar, registrant: create(:person), status: "attended")
          award = create(:scholarship, recipient: paid.registrant, amount_cents: 1_500, grant: nil)
          create(:allocation, source: award, allocatable: paid, amount: 1_500)
          sign_in admin

          get scholarships_events_path(event_kinds: [ "", "live", "other" ])
          expect(response.body).to include(CGI.escapeHTML(event_registrations_path(event_type: "live,other", funder: "awbw", organization_id: "none")))

          get scholarships_events_path(event_kinds: [ "" ])
          expect(response.body).to include(CGI.escapeHTML(event_registrations_path(funder: "awbw", organization_id: "none")))
        end
      end

      it "lists the organizations whose trainees received scholarships, with location" do
        org = create(:organization, name: "Harbor Program")
        create(:address, addressable: org, city: "Long Beach", state: "CA")
        reg = create(:event_registration, event: training, registrant: create(:person), status: "attended")
        create(:event_registration_organization, event_registration: reg, organization: org)
        award = create(:scholarship, recipient: reg.registrant, amount_cents: 2_500, grant: nil)
        create(:allocation, source: award, allocatable: reg, amount: 2_500)

        sign_in admin
        get scholarships_events_path

        expect(response.body).to include("Organizations with scholarships", "Harbor Program", "Long Beach, CA", "$25")
        # Across trainings, figures drill into the registrations index.
        expect(response.body).to include(CGI.escapeHTML(event_registrations_path(event_type: "trainings", scholarship: "yes", organization_id: org.id)))
      end

      it "adds a No organization row whose figures link to unlinked registrations" do
        reg = create(:event_registration, event: training, registrant: create(:person), status: "attended")
        award = create(:scholarship, recipient: reg.registrant, amount_cents: 1_500, grant: nil)
        create(:allocation, source: award, allocatable: reg, amount: 1_500)

        sign_in admin
        get scholarships_events_path

        expect(response.body).to include("No organization")
        expect(response.body).to include(CGI.escapeHTML(event_registrations_path(event_type: "trainings", funder: "awbw", organization_id: "none")))
      end

      it "lists the No organization row first" do
        org = create(:organization, name: "Aardvark Program")
        linked = create(:event_registration, event: training, registrant: create(:person), status: "attended")
        create(:event_registration_organization, event_registration: linked, organization: org)
        unlinked = create(:event_registration, event: training, registrant: create(:person), status: "attended")
        [ linked, unlinked ].each do |reg|
          award = create(:scholarship, recipient: reg.registrant, amount_cents: 1_000, grant: nil)
          create(:allocation, source: award, allocatable: reg, amount: 1_000)
        end

        sign_in admin
        get scholarships_events_path

        section = Nokogiri::HTML(response.body).xpath("//section[.//h3[contains(., 'Organizations with scholarships')]]")
        first_cells = section.css("tbody tr").map { |row| row.at_css("td").text.strip }
        expect(first_cells).to eq([ "No organization", "Aardvark Program" ])
      end

      it "carries the report's event search into the registrations index links" do
        reg = create(:event_registration, event: training, registrant: create(:person), status: "attended")
        award = create(:scholarship, recipient: reg.registrant, amount_cents: 1_500, grant: nil)
        create(:allocation, source: award, allocatable: reg, amount: 1_500)

        sign_in admin
        get scholarships_events_path(search: "TAC")

        expect(response.body).to include(CGI.escapeHTML(event_registrations_path(event_type: "trainings", event_search: "TAC", funder: "awbw", organization_id: "none")))
      end

      it "drills into the training's registrants when filtered to one event" do
        reg = create(:event_registration, event: training, registrant: create(:person), status: "attended")
        award = create(:scholarship, recipient: reg.registrant, amount_cents: 1_500, grant: nil)
        create(:allocation, source: award, allocatable: reg, amount: 1_500)

        sign_in admin
        get scholarships_events_path(event_id: training.id)

        expect(response.body).to include(CGI.escapeHTML(registrants_event_path(training, scholarship: "yes", organization_id: "none")))
        expect(response.body).not_to include(event_registrations_path(event_type: "trainings"))
      end

      it "links a year subtotal to that year's registrations" do
        reg = create(:event_registration, event: training, registrant: create(:person), status: "attended")
        award = create(:scholarship, recipient: reg.registrant, amount_cents: 1_500, grant: nil)
        create(:allocation, source: award, allocatable: reg, amount: 1_500)
        create(:event, facilitator_training: true, start_date: Date.new(2025, 5, 1))

        sign_in admin
        get scholarships_events_path

        expect(response.body).to include(CGI.escapeHTML(event_registrations_path(event_type: "trainings", event_year: 2026, funder: "awbw")))
        # A training row drills into that training's roster.
        expect(response.body).to include(CGI.escapeHTML(registrants_event_path(training, funder: "awbw")))
      end

      it "drops the funded/unfunded columns when the funding toggle is set to totals" do
        org = create(:organization, name: "Harbor Program")
        reg = create(:event_registration, event: training, registrant: create(:person), status: "attended")
        create(:event_registration_organization, event_registration: reg, organization: org)
        award = create(:scholarship, recipient: reg.registrant, amount_cents: 2_500, grant: nil)
        create(:allocation, source: award, allocatable: reg, amount: 2_500)
        sign_in admin

        get scholarships_events_path
        headers = Nokogiri::HTML(response.body).css("th").map { |th| th.text.strip }
        expect(headers).to include("Funded", "Unfunded", "Total")
        # One toggle on the training table, one on the organizations table.
        expect(Nokogiri::HTML(response.body).css("nav[aria-label='Funded vs unfunded']").size).to eq(2)

        get scholarships_events_path(funding: "totals")
        page = Nokogiri::HTML(response.body)
        headers = page.css("th").map { |th| th.text.strip }
        expect(headers).not_to include("Funded", "Unfunded")
        expect(headers).to include("Total")
        expect(response.body).to include("Harbor Program")
        # The filter form keeps the toggle when filters change.
        expect(page.at_css("input[type=hidden][name=funding]")["value"]).to eq("totals")
      end

      it "combines the totals-only and combined layouts" do
        sign_in admin
        get scholarships_events_path(funding: "totals", view: "combined")
        expect(response).to have_http_status(:ok)
        headers = Nokogiri::HTML(response.body).css("th").map { |th| th.text.strip }
        expect(headers).not_to include("Funded", "Unfunded")
      end

      it "renders the combined-cell layout when the view toggle is set" do
        sign_in admin
        get scholarships_events_path(view: "combined")
        # Combined view folds the two count/$ column groups into one; the split
        # view's separate headers are gone.
        expect(response.body).to include("Event scholarships")
        expect(response.body).not_to include("# of scholarships", "$ of scholarships")
      end

      it "narrows to trainings whose abbreviation matches the search" do
        sign_in admin
        get scholarships_events_path(search: "TAC")
        # Abbreviations head the report columns; the excluded training's is absent
        # (its title still appears in the always-full Event dropdown).
        expect(response.body).to include("TAC261")
        expect(response.body).not_to include("OND100")
      end

      it "narrows to trainings whose title matches the search" do
        sign_in admin
        get scholarships_events_path(search: "Self-paced")
        expect(response.body).to include("OND100")
        expect(response.body).not_to include("TAC261")
      end

      it "expands a training row to list its scholarship recipients and amounts, split funded vs unfunded" do
        funder = create(:organization, name: "Community Trust")
        funded_person = create(:person, first_name: "Fern", last_name: "Funded")
        unfunded_person = create(:person, first_name: "Uma", last_name: "Unfunded")
        funded_reg = create(:event_registration, event: training, registrant: funded_person, status: "attended")
        unfunded_reg = create(:event_registration, event: training, registrant: unfunded_person, status: "attended")
        funded_award = create(:scholarship, recipient: funded_person, amount_cents: 4_000, grant: create(:grant, funder: funder))
        create(:allocation, source: funded_award, allocatable: funded_reg, amount: 4_000)
        unfunded_award = create(:scholarship, recipient: unfunded_person, amount_cents: 2_500, grant: nil)
        create(:allocation, source: unfunded_award, allocatable: unfunded_reg, amount: 2_500)

        sign_in admin
        get scholarships_events_path
        expect(response.body).to include("Fern Funded", "Uma Unfunded")
        expect(response.body).to include("$40", "$25")
        # Each recipient links into that training's registrants, filtered to them,
        # stamped so the eyebrow returns to the report.
        expect(response.body).to include("registrant_ids=#{funded_person.id}", "return_to=scholarships")
      end

      it "narrows to trainings a selected funder scholarshipped" do
        funder = create(:organization, name: "Community Trust")
        person = create(:person)
        reg = create(:event_registration, event: training, registrant: person, status: "attended")
        award = create(:scholarship, recipient: person, amount_cents: 4_000, grant: create(:grant, funder: funder))
        create(:allocation, source: award, allocatable: reg, amount: 4_000)

        sign_in admin
        get scholarships_events_path(funder_sgid: funder.to_signed_global_id.to_s)
        expect(response.body).to include("TAC261")
        expect(response.body).not_to include("OND100")
      end
    end

    context "as non-admin" do
      it "redirects" do
        sign_in user
        get scholarships_events_path
        expect(response).to redirect_to(root_path)
      end
    end
  end

  describe "GET /sample_ticket" do
    context "as admin" do
      before { sign_in admin }

      it "renders a preview ticket for a data-free sample registration" do
        get sample_ticket_event_path(event)
        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Sample ticket preview")
        expect(response.body).to include("Sample Person")
      end

      it "never reads from a real registration, even when the event has one" do
        registrant = create(:person, first_name: "Realname", last_name: "Smith")
        create(:event_registration, event:, registrant:)
        get sample_ticket_event_path(event)
        expect(response.body).to include("Sample Person")
        expect(response.body).not_to include("Realname")
      end

      it "materializes the built-in callouts so the preview reads from real rows" do
        expect { get sample_ticket_event_path(event) }
          .to change { event.registration_ticket_callouts.builtin.count }.from(0).to(9)
      end

      it "logs an Ahoy page-view event" do
        expect(Analytics::AhoyTracker).to receive(:track_event).with(anything, "view.events.sample_ticket", { event_id: event.id })
        get sample_ticket_event_path(event)
      end

      it "renders a published custom callout as a link to its detail page" do
        callout = create(:registration_ticket_callout, event: event,
                         title: "Parking & directions", description: "<p>Lot B</p>")
        get sample_ticket_event_path(event)
        expect(response.body).to include("Parking &amp; directions")
        expect(response.body).to include(
          event_registration_ticket_callout_path(event, callout, return_to: "sample_ticket")
        )
      end

      it "omits an unpublished callout by default" do
        create(:registration_ticket_callout, :hidden, event: event, title: "Draft note")
        get sample_ticket_event_path(event)
        expect(response.body).not_to include("Draft note")
      end

      it "reveals unpublished built-in and custom callouts with ?options=all" do
        create(:registration_ticket_callout, :hidden, event: event, title: "Draft note")
        get sample_ticket_event_path(event, options: "all")
        expect(response.body).to include("Draft note")
        # The built-ins seed hidden, so they only appear here — and the ticket
        # renders them against the unsaved sample's sentinel slug without raising.
        expect(response.body).to include("Frequently asked questions")
      end

      it "links behavioral built-in cards to their in-memory sample preview pages" do
        get sample_ticket_event_path(event, options: "all")
        expect(response.body).to include(sample_payment_event_path(event))
      end

      it "previews a published scholarship/CE card even when the event config is incomplete" do
        no_form = create(:event)
        BuiltinCallouts.seed(no_form)
        # An event with no scholarship form has a scholarship "config gap"
        # (BuiltinCalloutCards.config_gap) that hides the card on a real ticket;
        # the preview shows it anyway (via ?options=all, which also flags the
        # sample registrant as having requested it) so the admin can see and
        # click it while finishing setup. Only scholarship/CE bypass this way —
        # payment and videoconference describe the event itself (its real cost,
        # its real join link), so there's nothing truthful to preview when the
        # event isn't actually configured for them.
        no_form.registration_ticket_callouts.find_by(builtin_key: "scholarship").update!(hidden: false)
        get sample_ticket_event_path(no_form, options: "all")
        expect(response.body).to include(sample_scholarship_event_path(no_form))
      end

      it "still hides the payment card for a free event even with ?options=all" do
        free = create(:event, cost_cents: 0)
        BuiltinCallouts.seed(free)
        free.registration_ticket_callouts.find_by(builtin_key: "payment").update!(hidden: false)
        get sample_ticket_event_path(free, options: "all")
        expect(response.body).not_to include(sample_payment_event_path(free))
      end

      it "models a typical registrant by default, hiding scholarship and CE" do
        get sample_ticket_event_path(event)
        expect(response.body).not_to include("Your scholarship request and award")
        expect(response.body).not_to include("CE hours")
        expect(response.body).to include("Show all options")
      end

      it "turns on every option with ?options=all" do
        get sample_ticket_event_path(event, options: "all")
        expect(response.body).to include("Your scholarship request and award")
        expect(response.body).to include("CE hours")
        expect(response.body).to include("Show typical ticket")
      end

      it "does not create a registration" do
        expect { get sample_ticket_event_path(event) }
          .not_to change(EventRegistration, :count)
      end
    end

    context "as non-admin" do
      it "redirects" do
        sign_in user
        get sample_ticket_event_path(event)
        expect(response).to redirect_to(root_path)
      end
    end
  end

  describe "sample callout previews" do
    let(:event) { create(:event, ce_hours_offered: 6, videoconference_url: "https://example.com/vc") }

    sample_paths = {
      "payment" => :sample_payment_event_path,
      "certificate" => :sample_certificate_event_path,
      "scholarship" => :sample_scholarship_event_path,
      "ce" => :sample_ce_event_path,
      "ce_certificate" => :sample_ce_certificate_event_path,
      "videoconference" => :sample_videoconference_event_path,
      "staff" => :sample_staff_event_path
    }

    context "as admin" do
      before { sign_in admin }

      sample_paths.each do |name, helper|
        it "renders the #{name} preview for a data-free sample, back-linked to the ticket, without persisting" do
          expect { get public_send(helper, event) }
            .not_to change(EventRegistration, :count)
          expect(response).to have_http_status(:ok)
          expect(response.body).to include(sample_ticket_event_path(event))
        end
      end

      it "does not expose a Pay action on the payment preview" do
        event.update!(cost_cents: 5000)
        get sample_payment_event_path(event)
        expect(response.body).not_to include(registration_pay_path("sample"))
      end
    end

    context "as a non-admin" do
      it "redirects a signed-in non-admin" do
        sign_in user
        get sample_payment_event_path(event)
        expect(response).to redirect_to(root_path)
      end

      it "requires login" do
        get sample_payment_event_path(event)
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  describe "GET /new" do
    context "as admin" do
      it "renders successfully" do
        sign_in admin
        get new_event_path
        expect(response).to have_http_status(:ok)
      end

      it "renders the built-in callouts as editable rows before the first save" do
        sign_in admin
        get new_event_path
        # Built-in rows are built in memory, so their title is editable and the
        # builtin_key round-trips as a hidden field.
        expect(response.body).to include("Frequently asked questions")
        expect(response.body).to include('name="event[registration_ticket_callouts_attributes][0][builtin_key]"')
      end
    end

    context "as non-admin" do
      it "redirects" do
        sign_in user
        get new_event_path
        expect(response).to redirect_to(root_path)
      end
    end
  end

  describe "per-day times on the edit form" do
    let(:pacific) { ActiveSupport::TimeZone[Event::PROGRAM_ZONE] }
    let(:event) { create(:event, start_date: pacific.local(2026, 7, 23, 9), end_date: pacific.local(2026, 7, 24, 16)) }

    before { sign_in admin }

    it "offers a row per day, unchecked by default" do
      get edit_event_path(event)
      page = Capybara.string(response.body)

      expect(page).to have_unchecked_field("event_custom_daily_times", visible: :all)
      expect(page).to have_field("event[event_days_attributes][1][start_time]", with: "09:00", visible: :all)
    end

    it "leaves the toggle off a single-day event" do
      event.update!(end_date: pacific.local(2026, 7, 23, 16))
      get edit_event_path(event)

      expect(response.body).not_to include("event[custom_daily_times]")
    end

    it "saves each day's times" do
      patch event_path(event), params: { event: { custom_daily_times: "1", event_days_attributes: {
        "0" => { day_number: "1", start_time: "09:00", end_time: "16:00" },
        "1" => { day_number: "2", start_time: "10:00", end_time: "13:00" }
      } } }

      expect(event.reload.event_days.last.ends_at).to eq(pacific.local(2026, 7, 24, 13))
    end
  end

  describe "GET /edit registration form section" do
    let(:event) { create(:event) }

    before { sign_in admin }

    it "shows preview links for enabled add-ons" do
      create(:event_form, event: event, form: create(:form, :standalone, role: "scholarship", name: "Scholarship"), role: "scholarship")
      create(:event_form, event: event, form: create(:form, :standalone, role: "bulk_payment", name: "Bulk"), role: "bulk_payment")
      get edit_event_path(event)
      expect(response.body).to include("Preview scholarship form")
      expect(response.body).to include("scholarship_requested=true")
      expect(response.body).to include("Preview bulk payment page")
      expect(response.body).to include("/events/#{event.id}/bulk_payment/new")
    end

    it "omits preview links when add-ons are disabled" do
      get edit_event_path(event)
      expect(response.body).not_to include("Preview scholarship form")
      expect(response.body).not_to include("Preview bulk payment page")
    end

    it "pre-selects the template passed via ?template so submitting saves it" do
      get edit_event_path(event, template: "hero")
      expect(Capybara.string(response.body)).to have_checked_field("event[template]", with: "hero")
    end

    it "opens the Event show page section when arriving with ?section=page_content" do
      get edit_event_path(event, section: "page_content")
      expect(Capybara.string(response.body).find("#page_content", visible: :all)[:class]).not_to include("hidden")
    end

    it "leaves the Event show page section collapsed by default" do
      get edit_event_path(event)
      expect(Capybara.string(response.body).find("#page_content", visible: :all)[:class]).to include("hidden")
    end

    it "renders the visibility flags, including publicly registerable, with definitions" do
      get edit_event_path(event)

      expect(response.body).to include('name="event[public_registration_enabled]"')
      expect(response.body).to include('name="event[publicly_visible]"')
      expect(response.body).to include(VisibilityFlagsHelper::FLAG_DEFINITIONS[:public_registration_enabled][:description])
    end

    it "renders the built-in 'Handouts' content card as an editable row" do
      get edit_event_path(event)
      expect(response.body).to include("Registration ticket callouts")
      expect(response.body).to include("Handouts")
      # Its text lives on the callout row, not the removed event columns.
      expect(response.body).not_to include("event[event_details_label]")
    end

    it "previews the app-controlled built-in callouts (greyed, non-editable)" do
      get edit_event_path(event)
      expect(response.body).to include("Frequently asked questions")
    end

    it "renders the CE deadline fields in the continuing education settings" do
      create(:form, :standalone, role: "continuing_education", name: "CE")
      get edit_event_path(event)
      expect(response.body).to include('name="event[ce_hours_request_deadline]"')
      expect(response.body).to include('name="event[ce_payment_due_deadline_date]"')
      expect(response.body).to include('name="event[ce_payment_due_deadline_time]"')
      expect(response.body).to include("Request CE credit by")
      expect(response.body).to include('name="event[ce_timesheets_enabled]"')
      expect(response.body).to include('name="event[ce_timesheet_opens_offset_minutes]"')
      expect(response.body).to include('name="event[ce_timesheet_closes_at_date]"')
    end

    it "links to the sample ticket preview from the callouts section" do
      get edit_event_path(event)
      expect(response.body).to include("Preview sample ticket")
      expect(response.body).to include(sample_ticket_event_path(event, return_to: "edit_callouts"))
    end
  end

  describe "POST /create" do
    context "as admin" do
      before { sign_in admin }

      it "creates event" do
        expect {
          post events_path, params: valid_params
        }.to change(Event, :count).by(1)
      end

      it "redirects to the created event" do
        post events_path, params: valid_params
        expect(response).to redirect_to(event_url(Event.last))
      end

      it "redirects with 303 See Other so Turbo advances past the form" do
        post events_path, params: valid_params
        expect(response).to have_http_status(:see_other)
      end

      it "persists edited built-in callouts from the new form without duplicating them" do
        params = valid_params.deep_dup
        params[:event][:registration_ticket_callouts_attributes] = {
          "0" => { builtin_key: "payment", title: "Pay your balance", subtitle: "view balance", callout_type: "action", color_class: "orange", published: "1" },
          "1" => { builtin_key: "faq", title: "Frequently asked questions", callout_type: "reference", color_class: "blue", published: "0" }
        }

        expect { post events_path, params: params }.to change(Event, :count).by(1)

        created = Event.order(created_at: :desc).first
        # The two submitted built-ins persist their edits, and the post-save seed
        # fills the rest — every seeded built-in key present exactly once, including
        # the single post-event survey callout.
        expect(created.registration_ticket_callouts.builtin.pluck(:builtin_key)).to contain_exactly(
          "payment", "certificate", "scholarship", "ce_hours", "videoconference", "staff", "handouts", "faq",
          "feedback_surveys"
        )
        payment = created.registration_ticket_callouts.find_by(builtin_key: "payment")
        expect(payment.title).to eq("Pay your balance")
        expect(payment.published?).to be true
      end

      it "stores start_date/end_date in UTC when created by user in Pacific time zone" do
        admin_pt = create(:user, :admin, time_zone: "Pacific Time (US & Canada)")
        sign_in admin_pt
        # date+time inputs send separate values — interpreted in request's Time.zone (PT)
        # 12:00–13:00 PT (PDT) on 2025-06-15 = 19:00–20:00 UTC
        post events_url, params: { event: {
          title: "PT event",
          description: "desc",
          start_date_date: "2025-06-15",
          start_date_time: "12:00",
          end_date_date: "2025-06-15",
          end_date_time: "13:00",
          registration_close_date: 1.day.ago,
          public: true
        } }

        created = Event.order(created_at: :desc).first
        expect(response).to redirect_to(event_url(created))
        expect(created.start_date.utc).to eq(Time.utc(2025, 6, 15, 19, 0, 0))
        expect(created.end_date.utc).to eq(Time.utc(2025, 6, 15, 20, 0, 0))
      end

      it "stores start_date/end_date in UTC when created by user in Eastern time zone" do
        admin_et = create(:user, :admin, time_zone: "Eastern Time (US & Canada)")
        sign_in admin_et
        # 15:00–16:00 ET (EDT) on 2025-06-15 = 19:00–20:00 UTC
        post events_url, params: { event: {
          title: "ET event",
          description: "desc",
          start_date_date: "2025-06-15",
          start_date_time: "15:00",
          end_date_date: "2025-06-15",
          end_date_time: "16:00",
          registration_close_date: 1.day.ago,
          public: true
        } }

        created = Event.order(created_at: :desc).first
        expect(response).to redirect_to(event_url(created))
        expect(created.start_date.utc).to eq(Time.utc(2025, 6, 15, 19, 0, 0))
        expect(created.end_date.utc).to eq(Time.utc(2025, 6, 15, 20, 0, 0))
      end
    end

    context "as non-admin" do
      before { sign_in user }

      it "does not create event" do
        expect {
          post events_path, params: valid_params
        }.not_to change(Event, :count)
      end

      it "redirects" do
        post events_path, params: valid_params
        expect(response).to redirect_to(root_path)
      end
    end

    context "when validation fails" do
      before { sign_in admin }

      it "re-renders the registration form selections the admin had chosen" do
        reg_form = create(:form, :standalone, role: "registration", name: "Custom Registration")
        scholarship_form = create(:form, :standalone, role: "scholarship")
        bulk_payment_form = create(:form, :standalone, role: "bulk_payment")

        post events_path, params: { event: {
          title: "Missing dates",
          start_date_date: "",
          start_date_time: "",
          end_date_date: "",
          end_date_time: "",
          registration_form_id: reg_form.id,
          scholarship_form_id: scholarship_form.id,
          bulk_payment_form_id: bulk_payment_form.id
        } }

        expect(response).to have_http_status(:unprocessable_content)
        page = Capybara.string(response.body)
        expect(page).to have_field("event[scholarship_form_id]", checked: true)
        expect(page).to have_field("event[bulk_payment_form_id]", checked: true)
        expect(response.body).to include("value=\"#{reg_form.id}\" selected")
      end

      it "retains selected sector and category checkboxes" do
        sector = create(:sector, :published)
        category = create(:category, :published, category_type: create(:category_type, :published))

        post events_path, params: { event: {
          title: "Missing dates",
          start_date_date: "",
          start_date_time: "",
          end_date_date: "",
          end_date_time: "",
          sector_ids: [ "", sector.id.to_s ],
          category_ids: [ "", category.id.to_s ]
        } }

        expect(response).to have_http_status(:unprocessable_content)
        page = Capybara.string(response.body)
        expect(page).to have_checked_field("event_sector_ids_#{sector.id}")
        expect(page).to have_checked_field("event_category_ids_#{category.id}")
      end
    end
  end

  describe "PATCH /update" do
    let(:update_params) { { event: { title: "Updated" } } }

    context "as admin" do
      before { sign_in admin }

      it "updates event" do
        patch event_path(event), params: update_params
        expect(event.reload.title).to eq("Updated")
      end

      it "redirects to the event dashboard" do
        patch event_path(event), params: update_params
        expect(response).to redirect_to(dashboard_event_path(event))
      end

      it "persists the show-details-on-registration toggle" do
        event.update!(autoshow_registration_details: false)
        patch event_path(event), params: { event: { autoshow_registration_details: "1" } }
        expect(event.reload.autoshow_registration_details).to be(true)
      end

      it "persists the facilitator training flag" do
        patch event_path(event), params: { event: { facilitator_training: "1" } }
        expect(event.reload.facilitator_training).to be(true)
      end

      it "persists the training completion deadline" do
        patch event_path(event), params: { event: { completion_deadline: "2026-08-30" } }
        expect(event.reload.completion_deadline).to eq(Date.new(2026, 8, 30))
      end

      it "persists the registration detail hints" do
        patch event_path(event), params: { event: {
          hint_dates: "must attend both days",
          hint_registration_cost: "due within 3 weeks of registration"
        } }
        expect(event.reload.hint_dates).to eq("must attend both days")
        expect(event.hint_registration_cost).to eq("due within 3 weeks of registration")
      end

      it "persists the CE deadlines" do
        patch event_path(event), params: { event: {
          ce_hours_request_deadline: "2026-07-01",
          ce_payment_due_deadline_date: "2026-08-15",
          ce_payment_due_deadline_time: "09:00"
        } }
        expect(event.reload.ce_hours_request_deadline).to eq(Date.new(2026, 7, 1))
        pacific = event.ce_payment_due_deadline.in_time_zone("Pacific Time (US & Canada)")
        expect(pacific.strftime("%Y-%m-%d %H:%M")).to eq("2026-08-15 09:00")
      end

      it "persists the CE timesheet settings" do
        patch event_path(event), params: { event: {
          ce_timesheets_enabled: "0",
          ce_timesheet_opens_offset_minutes: "-60",
          ce_timesheet_closes_at_date: (event.start_date + 7.days).strftime("%Y-%m-%d"),
          ce_timesheet_closes_at_time: "17:00"
        } }
        event.reload
        expect(event.ce_timesheets_enabled).to be(false)
        expect(event.ce_timesheet_opens_offset_minutes).to eq(-60)
        expect(event.ce_timesheet_closes_at.in_time_zone("Pacific Time (US & Canada)").strftime("%H:%M")).to eq("17:00")
      end

      it "links a form to a callout via nested attributes" do
        callout = create(:registration_ticket_callout, event:)
        form = create(:form)
        patch event_path(event), params: { event: {
          registration_ticket_callouts_attributes: { "0" => { id: callout.id,
            registration_ticket_callout_forms_attributes: { "0" => { form_id: form.id } } } }
        } }
        expect(callout.reload.forms).to eq([ form ])
      end

      it "won't link a form that isn't anonymous as the CE hours evaluation" do
        callout = create(:registration_ticket_callout, event:, builtin_key: "ce_hours")
        form = create(:form, name: "CE eval")
        patch event_path(event), params: { event: {
          registration_ticket_callouts_attributes: { "0" => { id: callout.id,
            registration_ticket_callout_forms_attributes: { "0" => { form_id: form.id } } } }
        } }
        expect(response).to have_http_status(:unprocessable_content)
        expect(response.body).to include("CE hours evaluation (CE eval) must have anonymous responses turned on")
        expect(callout.reload.forms).to be_empty
      end

      it "adds event staff via nested attributes" do
        person = create(:person)
        patch event_path(event), params: { event: {
          event_staffs_attributes: { "0" => { person_id: person.id, title: "Lead facilitator", expected_to_attend: "1" } }
        } }
        staff = event.reload.event_staffs.first
        expect(staff.person).to eq(person)
        expect(staff.title).to eq("Lead facilitator")
        expect(staff.expected_to_attend).to be(true)
      end
    end

    context "as non-admin" do
      before { sign_in user }

      it "does not update" do
        patch event_path(event), params: update_params
        expect(event.reload.title).not_to eq("Updated")
      end

      it "redirects" do
        patch event_path(event), params: update_params
        expect(response).to redirect_to(root_path)
      end
    end
  end

  describe "PATCH /preview" do
    context "as admin" do
      before { sign_in admin }

      it "renders the show template with preview changes" do
        patch preview_event_path(event), params: { event: { title: "Preview Title" } }
        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Preview Title")
        expect(response.body).to include("Preview")
      end

      it "does not persist changes to the database" do
        original_title = event.title
        patch preview_event_path(event), params: { event: { title: "Preview Title" } }
        expect(event.reload.title).to eq(original_title)
      end

      it "logs an Ahoy page-view event" do
        expect(Analytics::AhoyTracker).to receive(:track_event).with(anything, "view.events.preview", { event_id: event.id })
        patch preview_event_path(event), params: { event: { title: "Preview Title" } }
      end

      it "previews the submitted display template" do
        patch preview_event_path(event), params: { event: { template: "hero" } }
        expect(response).to have_http_status(:ok)
        expect(response.body).to include("from-brand-navy-950")
      end

      it "falls back to the none template when the submitted one is unknown" do
        patch preview_event_path(event), params: { event: { template: "bogus" } }
        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include("from-brand-navy-950")
      end
    end

    context "as non-admin non-owner" do
      before { sign_in user }

      it "redirects" do
        patch preview_event_path(event), params: { event: { title: "Preview Title" } }
        expect(response).to redirect_to(root_path)
      end
    end

    context "as owner" do
      let(:owned_event) { create(:event, created_by: user) }

      before { sign_in user }

      it "renders the show template" do
        patch preview_event_path(owned_event), params: { event: { title: "Owner Preview" } }
        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Owner Preview")
      end
    end
  end

  describe "DELETE /destroy" do
    context "as admin" do
      before { sign_in admin }

      it "destroys event" do
        event
        expect {
          delete event_path(event)
        }.to change(Event, :count).by(-1)
      end

      context "when the event has form submissions" do
        before { create(:form_submission, :with_event, event: event) }

        it "does not destroy the event" do
          event
          expect {
            delete event_path(event)
          }.not_to change(Event, :count)
        end

        it "redirects back to the event with an alert" do
          delete event_path(event)

          expect(response).to redirect_to(event_path(event))
          follow_redirect!
          expect(flash[:alert]).to be_present
        end
      end

      context "when a registration has money allocated" do
        before do
          event.update!(cost_cents: 10_000)
          create(:allocation, allocatable: create(:event_registration, event: event), amount: 1_000)
        end

        it "keeps the event and says why" do
          expect { delete event_path(event) }.not_to change(Event, :count)

          expect(response).to redirect_to(event_path(event))
          expect(flash[:alert]).to include("financial records")
        end
      end
    end

    context "as non-admin" do
      before { sign_in user }

      it "does not destroy" do
        event
        expect {
          delete event_path(event)
        }.not_to change(Event, :count)
      end
    end
  end

  describe "GET /events/:id/registrants" do
    let(:person) { create(:person) }
    let!(:registration) { create(:event_registration, event: event, registrant: person) }

    before { sign_in admin }

    it "shows a transferred-in registrant's balance across both registrations" do
      paid_event = create(:event, cost_cents: 10_000)
      new_event = create(:event, cost_cents: 20_000)
      source = create(:event_registration, event: paid_event, status: "transferred_out")
      incoming = create(:event_registration, event: new_event, registrant: source.registrant,
        transferred_from_registration: source)
      create(:allocation, allocatable: source, amount: 4_000,
        source: create(:payment, person: source.registrant, amount_cents: 4_000, amount_cents_remaining: 4_000))
      create(:allocation, allocatable: incoming, amount: 1_000,
        source: create(:payment, person: source.registrant, amount_cents: 1_000, amount_cents_remaining: 1_000))

      get registrants_event_path(new_event)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("$50 due")
    end

    it "filters the roster by linked organization" do
      organization = create(:organization)
      linked = create(:event_registration, event: event, registrant: create(:person, first_name: "Linda", last_name: "Linked"))
      create(:event_registration_organization, event_registration: linked, organization: organization)

      get registrants_event_path(event, organization_id: organization.id)
      expect(response.body).to include("Linda")
      expect(response.body).not_to include(person.last_name)

      get registrants_event_path(event, organization_id: EventRegistration::NO_ORGANIZATION)
      expect(response.body).to include(person.last_name)
      expect(response.body).not_to include("Linda")
    end

    context "event staff section" do
      it "lists staff under the registrants with a bulleted total" do
        create(:event_staff, event: event, person: person, title: "Lead facilitator")
        other = create(:event_staff, event: event, person: create(:person, first_name: "Stella", last_name: "Staffer"), title: "Host")

        get registrants_event_path(event)

        page = Capybara.string(response.body)
        expect(page).to have_link("2 event staff", href: "#event-staff")
        section = page.find("#event-staff")
        expect(section).to have_text("Event staff (2)")
        expect(section).to have_text("Host")
        expect(section).to have_link(href: edit_event_staff_path(other))
        registered_row = section.find("##{ActionView::RecordIdentifier.dom_id(EventStaff.find_by(person: person))}")
        expect(registered_row).to have_link("Registered", href: edit_event_registration_path(registration, return_to: "registrants"))
        expect(registered_row.find("[role=tooltip]", visible: :all).text(:all)).to include("counts toward attendees")
        expect(section.find("##{ActionView::RecordIdentifier.dom_id(other)}")).to have_text("Not registered")
      end

      it "omits the section and total when the event has no staff" do
        get registrants_event_path(event)

        expect(response.body).not_to include("event-staff")
      end
    end

    context "eyebrow back link" do
      it "returns to the dashboard by default" do
        get registrants_event_path(event)

        expect(response.body).to include("← Dashboard")
      end
    end

    context "CE column links" do
      before { offer_ce!(event) }

      it "links a registrant without a CE registration to the new CE form" do
        get registrants_event_path(event)

        expect(response.body).to match(%r{/continuing_education_registrations/new\?[^"]*return_to=registrants})
      end

      it "links a registrant with a CE registration to its edit page" do
        ce = create(:continuing_education_registration, event_registration: registration,
          professional_license: create(:professional_license, :placeholder, person: person))

        get registrants_event_path(event)

        expect(response.body).to include(edit_continuing_education_registration_path(ce, return_to: "registrants"))
      end
    end

    context "over-allocated payment badge" do
      let(:event) { create(:event, cost_cents: 1_000) }

      it "flags an over-allocated registration in the payment column" do
        create(:allocation, allocatable: registration, amount: 1_000,
          source: create(:payment, amount_cents: 1_000, amount_cents_remaining: 1_000))
        event.update_columns(cost_cents: 600)

        get registrants_event_path(event)

        expect(response.body).to include("Check payments")
        expect(response.body).to include("$4 over-allocated")
      end

      it "does not flag a normally-paid registration" do
        create(:allocation, allocatable: registration, amount: 1_000,
          source: create(:payment, amount_cents: 1_000, amount_cents_remaining: 1_000))

        get registrants_event_path(event)

        expect(response.body).not_to include("Check payments")
      end
    end

    context "Ticket forms columns" do
      it "shows a completion column per form callout and links the submitter to their responses" do
        form = create(:form, name: "Feedback")
        field = create(:form_field, form:, name: "How was it?")
        callout = create(:registration_ticket_callout, event:, form:, title: "Post-event survey")
        EventRegistrationServices::CalloutFormSubmission.call(
          registration:, callout:, form:, form_params: { field.id.to_s => "Great" }
        )

        get registrants_event_path(event)

        expect(response.body).to include("Feedback")
        expect(Capybara.string(response.body)).to have_css("label[data-column-toggle-group-value='ticket_forms']", text: /Ticket\s*forms/)
        expect(response.body).to include(registration_callout_form_path(registration.slug, callout))
      end

      it "checks off an anonymous form the registrant completed" do
        form = create(:form, name: "Feedback", anonymous: true)
        field = create(:form_field, form:, name: "How was it?")
        callout = create(:registration_ticket_callout, event:, form:, title: "Post-event survey")
        EventRegistrationServices::CalloutFormSubmission.call(
          registration:, callout:, form:, form_params: { field.id.to_s => "Great" }
        )

        get registrants_event_path(event)

        expect(response.body).to include(registration_callout_form_path(registration.slug, callout, anchor: "form-#{form.id}"))
      end

      it "still shows a submission made before the form's role changed" do
        form = create(:form, name: "Day 1 survey", role: "day_1_survey")
        field = create(:form_field, form:, name: "How was it?")
        callout = create(:registration_ticket_callout, event:, form:, title: "Feedback surveys")
        EventRegistrationServices::CalloutFormSubmission.call(
          registration:, callout:, form:, form_params: { field.id.to_s => "Great" }
        )
        form.update!(role: "general")

        get registrants_event_path(event)

        expect(response.body).to include(registration_callout_form_path(registration.slug, callout, anchor: "form-#{form.id}"))
      end
    end

    context "Surveys columns" do
      it "shows a dated column per survey role, linking to the submission, without the ticket forms switch" do
        event.update!(facilitator_training: true)
        day_1 = create(:form, name: "Training feedback", role: "day_1_survey")
        create(:registration_ticket_callout, :hidden, event:, form: day_1)
        submission = create(:form_submission, form: day_1, event:, person:, created_at: Time.zone.local(2026, 10, 30, 15))

        get registrants_event_path(event)

        expect(response.body).to include("Surveys")
        expect(response.body).to include("Day 1 survey")
        expect(response.body).to include("Oct 30")
        expect(response.body).to include(event_registrant_submissions_path(event, person_id: person.id, anchor: "form-submission-#{submission.id}"))
        expect(response.body).not_to include("Ticket forms")
        expect(response.body).not_to include("Training feedback")
      end

      it "checks off an anonymous survey from the registrant's completion, with no submission to link to" do
        event.update!(facilitator_training: true)
        day_1 = create(:form, role: "day_1_survey", anonymous: true)
        create(:registration_ticket_callout, :hidden, event:, form: day_1)
        create(:form_completion, form: day_1, event:, person:, completed_on: Date.new(2026, 10, 30))

        get registrants_event_path(event)

        expect(response.body).to include("Day 1 survey")
        expect(response.body).to include("Oct 30")
        expect(response.body).not_to include("form-submission-")

        get registrants_event_path(event, format: :csv)

        expect(CSV.parse(response.body, headers: true).first["Day 1 survey"]).to eq("2026-10-30")
      end

      it "shows a survey answered for the event even after its callout is gone" do
        create(:form_submission, form: create(:form, role: "day_2_survey"), event:, person:)

        get registrants_event_path(event)

        expect(response.body).to include("Day 2 survey")
      end

      it "omits the switch when the event carries no survey" do
        get registrants_event_path(event)

        expect(response.body).not_to include(">Surveys<")
      end

      it "adds each survey's completion date to the CSV export" do
        create(:form_submission, form: create(:form, role: "post_event_survey"), event:, person:, created_at: Time.zone.local(2026, 11, 2, 10))

        get registrants_event_path(event, format: :csv)

        rows = CSV.parse(response.body, headers: true)
        expect(rows.first["Attendee survey"]).to eq("2026-11-02")
      end
    end

    context "Send bulk emails link" do
      it "reads 'Send bulk emails' with no filters and links without filter params" do
        get registrants_event_path(event)

        expect(response.body).to include(">Send bulk emails</a>")
        expect(response.body).not_to include("Send bulk emails (filtered)")
        expect(response.body).to include(CGI.escapeHTML(preview_reminder_event_path(event)))
      end

      it "reads 'Send bulk emails (filtered)' and forwards shared filters when a filter is active" do
        get registrants_event_path(event, scholarship: "yes", account_status: "invited")

        expect(response.body).to include("Send bulk emails (filtered)")
        expect(response.body).to include(CGI.escapeHTML(
          preview_reminder_event_path(event, scholarship: "yes", account_status: "invited")
        ))
      end

      it "forwards the shared text filters (city, comment, funder) too" do
        get registrants_event_path(event, city: "santa", comment: "ramp", funder_name: "acme")

        expect(response.body).to include("Send bulk emails (filtered)")
        expect(response.body).to include(CGI.escapeHTML(
          preview_reminder_event_path(event, funder_name: "acme", comment: "ramp", city: "santa")
        ))
      end

      it "does not treat roster-only filters (keyword) as reminder filters" do
        get registrants_event_path(event, keyword: "smith")

        expect(response.body).to include(">Send bulk emails</a>")
        expect(response.body).not_to include("Send bulk emails (filtered)")
      end
    end

    context "shared filter bar" do
      it "renders the Filters heading and a collapsed More filters toggle by default" do
        get registrants_event_path(event)

        expect(response.body).to include("fa-filter")
        expect(response.body).to include(">Filters<")
        expect(response.body).to include("More filters")
        expect(response.body).to include('id="more-filters-toggle" class="sr-only">')
      end

      it "opens the More filters section (checks the toggle) when a collapsed filter is active" do
        get registrants_event_path(event, account_status: "invited")

        expect(response.body).to include('id="more-filters-toggle" class="sr-only" checked>')
      end

      it "keeps the More filters section collapsed for a primary-row filter" do
        get registrants_event_path(event, keyword: "smith")

        expect(response.body).to include('id="more-filters-toggle" class="sr-only">')
      end
    end

    context "new roster filters" do
      let(:event) { create(:event, cost_cents: 10_000) }

      it "renders the new controls and relabeled options" do
        get registrants_event_path(event)

        expect(response.body).to include("Submission status")
        expect(response.body).to include("Funder")
        expect(response.body).to include("City name")
        expect(response.body).to include("Comment status")
        expect(response.body).to include("Comment text")
        expect(response.body).to include(">Attendance<")
        expect(response.body).to include("Agreed")
        expect(response.body).to include("Any status")
      end

      # The roster keyword box speaks the grammar every other box does
      # (ContactSearchable): words AND, "--" is either.
      it "narrows the roster by either of two keywords" do
        amy = create(:person, first_name: "Amykeyword", last_name: "One")
        aisha = create(:person, first_name: "Aishakeyword", last_name: "Two")
        sam = create(:person, first_name: "Samkeyword", last_name: "Three")
        [ amy, aisha, sam ].each { |registrant| create(:event_registration, event: event, registrant: registrant) }

        get registrants_event_path(event, keyword: "amykeyword--aishakeyword")

        expect(response.body).to include("Amykeyword", "Aishakeyword")
        expect(response.body).not_to include("Samkeyword")
      end

      it "makes every word in a roster keyword match, in any order" do
        match = create(:person, first_name: "Amykeyword", last_name: "Joneskeyword")
        half = create(:person, first_name: "Amykeyword", last_name: "Daviskeyword")
        [ match, half ].each { |registrant| create(:event_registration, event: event, registrant: registrant) }

        get registrants_event_path(event, keyword: "joneskeyword amykeyword")

        expect(response.body).to include("Joneskeyword")
        expect(response.body).not_to include("Daviskeyword")
      end

      it "ANDs the words inside each roster alternative and ORs the alternatives" do
        amy = create(:person, first_name: "Amykeyword", last_name: "Joneskeyword")
        mary = create(:person, first_name: "Marykeyword", last_name: "Daviskeyword")
        mixed = create(:person, first_name: "Amykeyword", last_name: "Daviskeyword")
        [ amy, mary, mixed ].each { |registrant| create(:event_registration, event: event, registrant: registrant) }

        get registrants_event_path(event, keyword: "amykeyword joneskeyword--marykeyword daviskeyword")

        expect(response.body).to include("Joneskeyword", "Marykeyword")
        expect(response.body).not_to include("Amykeyword Daviskeyword")
      end

      it "narrows the roster by work city" do
        here = create(:person, first_name: "Cityful", last_name: "Local")
        there = create(:person, first_name: "Faraway", last_name: "Person")
        create(:address, addressable: there, city: "Santa Monica")
        here_org = create(:organization)
        create(:address, addressable: here_org, city: "Santa Monica")
        create(:event_registration, event: event, registrant: here)
        create(:affiliation, person: here, organization: here_org)
        there_org = create(:organization)
        create(:address, addressable: there_org, city: "Portland")
        create(:event_registration, event: event, registrant: there)
        create(:affiliation, person: there, organization: there_org)

        get registrants_event_path(event, city: "santa")

        expect(response.body).to include("Cityful")
        expect(response.body).not_to include("Faraway")
      end

      # The City and State controls sit in the same filter form, so they have to
      # describe one address — otherwise a registrant working in two states matches
      # a city from one and the state from the other.
      it "matches the roster's city and state filters against the same work address" do
        person = create(:person, first_name: "Bistate", last_name: "Worker")
        registration = create(:event_registration, event: event, registrant: person)
        [ %w[Portland OR], %w[Seattle WA] ].each do |city, state|
          organization = create(:organization)
          create(:address, addressable: organization, city: city, state: state)
          create(:affiliation, person: registration.registrant, organization: organization)
        end

        get registrants_event_path(event, city: "Seattle", state: "WA")
        expect(response.body).to include("Bistate")

        get registrants_event_path(event, city: "Seattle", state: "OR")
        expect(response.body).not_to include("Bistate")
      end

      it "does not crash on the new funder / comment-text / submission filters" do
        get registrants_event_path(event, funder_name: "someone")
        expect(response).to have_http_status(:ok)
        get registrants_event_path(event, comment: "note")
        expect(response).to have_http_status(:ok)
        get registrants_event_path(event, submission_status: "multiple")
        expect(response).to have_http_status(:ok)
      end
    end

    it "hides cost-only filters (payment, scholarship, funder) on a free event" do
      free_event = create(:event, cost_cents: 0)
      get registrants_event_path(free_event)

      expect(Capybara.string(response.body)).to have_no_css("select#payment_status", visible: :all)
      expect(response.body).not_to include("Any payment method")
      expect(response.body).not_to include("Funder name")
      expect(response.body).not_to include("Any status")
    end

    it "notes Intends to pay under the CE badge while the CE balance is due" do
      event.update!(ce_hours_offered: 6)
      registration = create(:event_registration, event: event)
      ce = create(:continuing_education_registration, event_registration: registration, cost_cents: 15_000, intends_to_pay: true)

      get registrants_event_path(event)

      expect(Capybara.string(response.body).find("##{ActionView::RecordIdentifier.dom_id(registration, :ce_status)}")).to have_text("Intends to pay")

      create(:allocation, source: create(:payment), allocatable: ce, amount: ce.cost_cents)
      get registrants_event_path(event)

      expect(Capybara.string(response.body).find("##{ActionView::RecordIdentifier.dom_id(registration, :ce_status)}")).to have_no_text("Intends to pay")
    end

    context "CE timesheets link in bulk actions" do
      it "links to the CE attendance report for a CE-eligible event" do
        event.update!(ce_hours_offered: 6)
        get registrants_event_path(event)

        expect(response.body).to include("CE timesheets")
        expect(response.body).to include(attendance_event_path(event))
      end

      it "links the generic timesheets when the event offers no CE" do
        event.update!(ce_hours_offered: 0)
        get registrants_event_path(event)

        expect(response.body).not_to include("CE timesheets")
        expect(response.body).to include("Timesheets")
        expect(response.body).to include(attendance_event_path(event))
      end
    end

    context "filtering scholarship recipients by survey" do
      def recipient(first_name, survey_completed_at: nil)
        reg = create(:event_registration, event: event, post_survey_completed_at: survey_completed_at,
                     registrant: create(:person, first_name: first_name, last_name: "Recipient"))
        award = create(:scholarship, recipient: reg.registrant, amount_cents: 0, agreement_response_status: "accepted")
        create(:allocation, source: award, allocatable: reg, amount: 0)
      end

      before do
        callout = event.registration_ticket_callouts.create!(builtin_key: "scholarship", title: "Scholarship", callout_type: "action")
        callout.registration_ticket_callout_forms.create!(form: create(:form, role: "recipient_survey"), display_from: 1.day.ago)
        recipient("Filled", survey_completed_at: 1.day.ago)
        recipient("Owes")
      end

      it "lists recipients who still owe the survey" do
        get registrants_event_path(event, scholarship: "survey_not_done")

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Owes Recipient")
        expect(response.body).not_to include("Filled Recipient")
      end

      it "lists recipients who filled out the survey" do
        get registrants_event_path(event, scholarship: "survey_done")

        expect(response.body).to include("Filled Recipient")
        expect(response.body).not_to include("Owes Recipient")
      end
    end

    context "with unknown filter params" do
      it "does not crash on an invalid payment_status" do
        get registrants_event_path(event, payment_status: "bogus")

        expect(response).to have_http_status(:ok)
      end

      it "does not crash on an invalid scholarship status" do
        get registrants_event_path(event, scholarship: "bogus")

        expect(response).to have_http_status(:ok)
      end

      it "does not crash on an invalid funder" do
        get registrants_event_path(event, funder: "bogus")

        expect(response).to have_http_status(:ok)
      end

      it "does not crash on an invalid payment_method" do
        get registrants_event_path(event, payment_method: "bogus")

        expect(response).to have_http_status(:ok)
      end
    end

    context "payment method filter" do
      let(:event) { create(:event, cost_cents: 10_000) }

      let!(:ccn) do
        create(:event_registration, event: event, expected_payment_method: "Credit card (now)",
          registrant: create(:person, first_name: "Cardnow", last_name: "Payer"))
      end
      let!(:check) do
        create(:event_registration, event: event, expected_payment_method: "Check",
          registrant: create(:person, first_name: "Checkwriter", last_name: "Payer"))
      end
      let!(:buddy) do
        create(:event_registration, event: event, someone_else_will_pay: true,
          registrant: create(:person, first_name: "Sponsored", last_name: "Buddy"))
      end

      it "names each method in a Payment method column its switch reveals" do
        get registrants_event_path(event)

        page = Capybara.string(response.body)
        expect(page).to have_css("th[data-column-toggle-col='payment_method']", text: "Payment method", visible: :all)
        cells = page.all("td[data-column-toggle-col='payment_method']", visible: :all).map { |td| td.text(:all).squish }
        expect(cells).to include("Card", "Check", "Buddy")
      end

      it "splits paid, scholarship, and discount amounts into columns one Amounts switch reveals" do
        create(:allocation, source: create(:payment, amount_cents: 4_000, amount_cents_remaining: 4_000),
                            allocatable: check, amount: 4_000)
        create(:allocation, source: create(:scholarship, recipient: check.registrant, amount_cents: 3_000),
                            allocatable: check, amount: 3_000)
        create(:allocation, source: create(:discount, amount_cents: 1_000), allocatable: check, amount: 1_000)

        get registrants_event_path(event)

        page = Capybara.string(response.body)
        headers = page.all("th[data-column-toggle-col='amounts']", visible: :all).map { |th| th.text(:all).squish }
        expect(headers).to eq([ "Amount paid", "Scholarship amount", "Discount amount" ])

        amounts_for = ->(name) {
          page.find("tbody tr", text: name, visible: :all)
              .all("td[data-column-toggle-col='amounts']", visible: :all).map { |td| td.text(:all).squish }
        }
        expect(amounts_for.("Checkwriter")).to eq([ "$40.00", "$30.00", "$10.00" ])
        expect(amounts_for.("Cardnow")).to eq([ "—", "—", "—" ])
      end

      it "offers every method plus the buddy option in the filter" do
        get registrants_event_path(event)

        page = Capybara.string(response.body)
        expect(page).to have_css("option", exact_text: "Credit card", visible: :all)
        expect(page).to have_css("option", exact_text: "Check", visible: :all)
        expect(page).to have_css("option", exact_text: "Someone else will pay", visible: :all)
      end

      it "narrows the roster to the chosen method" do
        get registrants_event_path(event, payment_method: "Check")

        expect(response.body).to include("Checkwriter")
        expect(response.body).not_to include("Cardnow")
      end

      it "narrows the roster to buddy-system registrations" do
        get registrants_event_path(event, payment_method: "someone_else_will_pay")

        expect(response.body).to include("Sponsored")
        expect(response.body).not_to include("Cardnow")
      end

      it "includes the expected payment method and buddy columns in the CSV export" do
        get registrants_event_path(event, format: :csv)

        rows = CSV.parse(response.body, headers: true)
        expect(rows.headers).to include("Expected payment method", "Someone else will pay")
        expect(rows.find { |r| r["First name"] == "Cardnow" }["Expected payment method"]).to eq("Credit card (now)")
        expect(rows.find { |r| r["First name"] == "Sponsored" }["Someone else will pay"]).to eq("Yes")
      end
    end

    context "payment breakdown in the CSV export" do
      let(:event) { create(:event, cost_cents: 10_000) }

      it "splits the payment total into paid, scholarship, and discounted amounts beside it" do
        registration = create(:event_registration, event: event, registrant: create(:person, first_name: "Splitpay", last_name: "Payer"))
        create(:allocation, source: create(:payment, amount_cents: 4_000, amount_cents_remaining: nil), allocatable: registration, amount: 4_000)
        create(:allocation, source: create(:scholarship, recipient: registration.registrant, amount_cents: 3_500), allocatable: registration, amount: 3_500)
        create(:allocation, source: create(:discount, amount_cents: 2_500), allocatable: registration, amount: 2_500)

        get registrants_event_path(event, format: :csv)

        rows = CSV.parse(response.body, headers: true)
        total_index = rows.headers.index("Payment total")
        expect(rows.headers[total_index + 1, 3]).to eq([ "Paid amount", "Scholarship amount", "Discounted amount" ])
        row = rows.find { |r| r["First name"] == "Splitpay" }
        expect(row.fields[total_index, 4]).to eq([ "$100", "$40", "$35", "$25" ])
      end
    end

    context "transfers in the CSV export" do
      let(:old_event) { create(:event, cost_cents: 10_000) }
      let(:event) { create(:event, cost_cents: 10_000) }
      let(:registrant) { create(:person, first_name: "Movedover", last_name: "Registrant") }
      let(:source) { create(:event_registration, event: old_event, registrant: registrant, status: "transferred_out") }
      let!(:transferred_in) { create(:event_registration, event: event, registrant: registrant, transferred_from_registration: source) }

      def csv_row(for_event, **params)
        get registrants_event_path(for_event, format: :csv, **params)
        CSV.parse(response.body, headers: true).find { |r| r["First name"] == "Movedover" }
      end

      it "books each payment at the event of the registration it sits on, so the shared balance isn't counted twice" do
        create(:allocation, source: create(:payment, amount_cents: 6_000, amount_cents_remaining: nil), allocatable: source, amount: 6_000)
        create(:allocation, source: create(:payment, amount_cents: 4_000, amount_cents_remaining: nil), allocatable: transferred_in, amount: 4_000)

        new_row = csv_row(event)
        old_row = csv_row(old_event, status_filter: "inactive")

        columns = [ "Payment status", "Payment total", "Paid amount", "Other transfer registration total", "Other transfer registration paid" ]
        expect(new_row.to_h.values_at(*columns)).to eq([ "Paid", "$40", "$40", "$60", "$60" ])
        expect(old_row.to_h.values_at(*columns)).to eq([ "Paid", "$60", "$60", "$40", "$40" ])
      end

      it "marks a transferred-in registrant as the recipient of the scholarship awarded on the original registration" do
        scholarship = create(:scholarship, recipient: registrant, amount_cents: 10_000, tasks_completed: true)
        create(:allocation, source: scholarship, allocatable: source, amount: 10_000)

        row = csv_row(event)

        expect(row.to_h.values_at("Scholarship recipient", "Scholarship tasks completed", "Scholarship amount")).to eq([ "Yes", "Yes", "" ])
      end
    end

    context "funder filter" do
      it "narrows the roster to org-subsidized (unfunded) scholarship recipients" do
        subsidized = create(:event_registration, event: event, registrant: create(:person, first_name: "Orgsubsidized", last_name: "Recipient"))
        create(:allocation, source: create(:scholarship, recipient: subsidized.registrant, amount_cents: 1000),
                            allocatable: subsidized, amount: 1000)
        grant_funded = create(:event_registration, event: event, registrant: create(:person, first_name: "Grantfunded", last_name: "Recipient"))
        create(:allocation, source: create(:scholarship, recipient: grant_funded.registrant, grant: create(:grant), amount_cents: 1000),
                            allocatable: grant_funded, amount: 1000)

        get registrants_event_path(event, funder: "awbw")

        expect(response.body).to include("Orgsubsidized")
        expect(response.body).not_to include("Grantfunded")
      end
    end

    context "active/inactive filtering" do
      let(:active_person) { create(:person, first_name: "Activa", last_name: "Attendee") }
      let(:inactive_person) { create(:person, first_name: "Inactiva", last_name: "Cancelled") }
      let!(:active_registration) { create(:event_registration, event: event, registrant: active_person, status: "attended") }
      let!(:inactive_registration) { create(:event_registration, event: event, registrant: inactive_person, status: "cancelled") }

      it "shows active and inactive counts" do
        get registrants_event_path(event)

        # registration (default "registered") + active_registration are active
        expect(response.body).to include("Active <span class=\"text-gray-400\">(2)</span>")
        expect(response.body).to include("Inactive <span class=\"text-gray-400\">(1)</span>")
      end

      it "defaults to the active filter, hiding inactive registrants" do
        get registrants_event_path(event)

        expect(response.body).to include("Activa")
        expect(response.body).not_to include("Inactiva")
      end

      it "shows only inactive registrants when filtered to inactive" do
        get registrants_event_path(event, params: { status_filter: "inactive" })

        expect(response.body).to include("Inactiva")
        expect(response.body).not_to include("Activa")
      end

      it "honors an explicit attendance_status over the active/inactive filter" do
        get registrants_event_path(event, params: { attendance_status: "cancelled" })

        expect(response.body).to include("Inactiva")
        expect(response.body).not_to include("Activa")
      end

      it "filters to transferred-in registrations via the FK-backed value" do
        source = create(:event_registration, status: "transferred_out")
        incoming_person = create(:person, first_name: "Incomia", last_name: "Transferred")
        create(:event_registration, event: event, registrant: incoming_person, status: "registered", transferred_from_registration: source)

        get registrants_event_path(event, params: { attendance_status: "transferred_in" })

        expect(response.body).to include("Incomia")
        # The roster badge carries an "In" marker alongside the real status.
        expect(response.body).to include("Transferred in from another event")
        expect(response.body).not_to include("Activa")
        expect(response.body).not_to include("Inactiva")
      end

      it "warns on a transferred-out registration whose destination isn't recorded yet" do
        create(:event_registration, event: event, status: "transferred_out")

        get registrants_event_path(event, params: { attendance_status: "transferred_out" })

        expect(response.body).to include("Transfer incomplete — no destination event recorded yet")
      end

      it "keeps a no-show on record in the badge after the registrant transfers out" do
        reg = create(:event_registration, event: event, status: "no_show")
        reg.update!(status: "transferred_out")

        get registrants_event_path(event, params: { attendance_status: "transferred_out" })

        badge = Capybara.string(response.body).find("##{ActionView::RecordIdentifier.dom_id(reg, :attendance_status)}")
        expect(badge.text.squish).to include("No show Transferred out")
      end

      it "drops the warning once the transfer destination is recorded" do
        source = create(:event_registration, event: event, status: "transferred_out")
        create(:event_registration, registrant: source.registrant, transferred_from_registration: source)

        get registrants_event_path(event, params: { attendance_status: "transferred_out" })

        expect(response.body).not_to include("Transfer incomplete — no destination event recorded yet")
      end

      it "names the destination event on the transferred-out badge hover" do
        source = create(:event_registration, event: event, status: "transferred_out")
        destination_event = create(:event, title: "Destination Workshop", abbreviation: "DW101")
        create(:event_registration, event: destination_event, registrant: source.registrant, transferred_from_registration: source)

        get registrants_event_path(event, params: { attendance_status: "transferred_out" })

        badge = Capybara.string(response.body).find("##{ActionView::RecordIdentifier.dom_id(source, :attendance_status)}")
        expect(badge).to have_css("select[title='Transferred to DW101 · #{destination_event.decorate.title_with_month_year}']")
        expect(badge).to have_link("Manage transfer")
      end

      it "shows the active registrant count in the page heading" do
        get registrants_event_path(event)

        expect(response.body).to include("2 people")
      end
    end

    context "organization column" do
      let(:organization) { create(:organization, name: "Helping Hands") }

      # Scopes assertions to the registrant's org cell so generic words like
      # "None" in unrelated filter dropdowns don't cause false matches.
      def org_cell_text
        Nokogiri::HTML(response.body)
          .at_css("tr#registrant-row-#{registration.id} td[data-column-toggle-col='organization']")&.text&.squish
      end

      # Stores a submitted "organization_name" answer for the registrant, mirroring
      # what public registration captures, so the Pending/None chip logic has data.
      def submit_organization_name(name)
        registration_form = Form.find_by(name: "Registration") || create(:form, name: "Registration")
        field = registration_form.form_fields.find_by(field_identifier: "organization_name") ||
          create(:form_field, form: registration_form, field_identifier: "organization_name")
        create(:event_form, :registration, event: event, form: registration_form) unless event.registration_form
        submission = create(:form_submission, person: person, form: registration_form, event: event)
        create(:form_answer, form_submission: submission, form_field: field, submitted_answer: name)
      end

      it "links a linked organization chip to its profile with a pencil to the edit page" do
        create(:event_registration_organization, event_registration: registration, organization: organization)

        get registrants_event_path(event)

        expect(response.body).to include(organization_path(organization))
        expect(response.body).to include(link_organization_event_registration_path(registration, return_to: "registrants"))
      end

      it "shows a 'Pending' chip when a registrant submitted an org name but has no linked org" do
        submit_organization_name("Some Unlisted Org")

        get registrants_event_path(event)

        expect(org_cell_text).to include("Pending")
        expect(org_cell_text).not_to include("None")
      end

      it "shows a 'None' chip when a registrant has no linked org and submitted nothing" do
        get registrants_event_path(event)

        expect(org_cell_text).to include("None")
        expect(org_cell_text).not_to include("Pending")
      end

      it "ignores an org name submitted for another event on the shared registration form" do
        submit_organization_name("Some Unlisted Org")
        FormSubmission.where(person: person).update(event: create(:event))

        get registrants_event_path(event)

        expect(org_cell_text).to include("None")
        expect(org_cell_text).not_to include("Pending")
      end

      it "does not show a 'Pending' chip when an org is linked, even if the submitted name differs" do
        create(:event_registration_organization, event_registration: registration, organization: organization)
        submit_organization_name("A Different Unlisted Agency")

        get registrants_event_path(event)

        expect(org_cell_text).to include(organization.name)
        expect(org_cell_text).not_to include("Pending")
      end

      it "does not show 'Pending' when the submitted name matches a linked org" do
        create(:event_registration_organization, event_registration: registration, organization: organization)
        submit_organization_name(organization.name)

        get registrants_event_path(event)

        expect(org_cell_text).to include(organization.name)
        expect(org_cell_text).not_to include("Pending")
      end
    end

    context "readiness filtering" do
      let(:ready_person) { create(:person, first_name: "Reada", last_name: "Paidinfull") }
      let(:not_ready_person) { create(:person, first_name: "Nottaready", last_name: "Owes") }
      let!(:ready_registration) { create(:event_registration, event: event, registrant: ready_person, status: "registered") }
      let!(:not_ready_registration) { create(:event_registration, event: event, registrant: not_ready_person, status: "registered") }

      before do
        # Pay `ready_registration` in full and link an org so it clears the
        # pre-event checklist; `not_ready_registration` stays unpaid → not ready.
        create(:allocation,
          source: create(:payment, amount_cents: event.cost_cents, amount_cents_remaining: event.cost_cents),
          allocatable: ready_registration, amount: event.cost_cents)
        create(:event_registration_organization, event_registration: ready_registration, organization: create(:organization))
      end

      it "renders the combined Progress column with the right badge labels" do
        get registrants_event_path(event)

        expect(response.body).to include("Progress")
        expect(response.body).to include("Ready")
        expect(response.body).to include("Not ready")
      end

      it "shows a two-word reason under the Not ready badge" do
        get registrants_event_path(event)

        # Nottaready is unpaid on a paid event
        expect(response.body).to include("Payment due")
      end

      it "shows the Certificate pending badge with a cert-type subtext once an event-ready registrant has attended" do
        ready_registration.update!(status: "attended")

        get registrants_event_path(event)

        expect(response.body).to include("Certificate pending")
        expect(response.body).to include(">Registration<")
      end

      it "shows only not-ready registrants when filtered to not_ready" do
        get registrants_event_path(event, params: { readiness: "not_ready" })

        expect(response.body).to include("Nottaready")
        expect(response.body).not_to include("Reada")
      end

      it "shows only ready registrants when filtered to ready" do
        get registrants_event_path(event, params: { readiness: "ready" })

        expect(response.body).to include("Reada")
        expect(response.body).not_to include("Nottaready")
      end

      it "excludes an attended registrant from 'completed' until the certificate is sent" do
        ready_registration.update!(status: "attended")

        get registrants_event_path(event, params: { readiness: "completed" })

        expect(response.body).not_to include("Reada")
        expect(response.body).not_to include("Nottaready")
      end

      it "shows a registrant under 'completed' once attended and the certificate is sent" do
        ready_registration.update!(status: "attended", certificate_sent_at: Time.current)

        get registrants_event_path(event, params: { readiness: "completed" })

        expect(response.body).to include("Reada")
        expect(response.body).not_to include("Nottaready")
      end

      it "does not crash on an invalid readiness filter" do
        get registrants_event_path(event, params: { readiness: "bogus" })

        expect(response).to have_http_status(:ok)
      end
    end

    context "event heading" do
      it "shows the event title and date range after the heading" do
        event.update!(start_date: Time.zone.local(2026, 6, 2, 9), end_date: Time.zone.local(2026, 6, 2, 17))

        get registrants_event_path(event)

        expect(response.body).to include(event.title)
        expect(response.body).to include(event.decorate.date_range)
      end
    end

    context "confirmed column toggle" do
      it "renders the slide toggle for confirmed column" do
        get registrants_event_path(event)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('data-controller="column-toggle"')
        expect(response.body).to include("Account")
      end

      it "renders confirmed column header hidden by default" do
        get registrants_event_path(event)

        expect(response.body).to include("data-column-toggle-col")
      end

      context "when registrant has portal access" do
        let(:person) { create(:person, user: create(:user).tap { |user| AccountRoles.grant!(user, :basic) }) }

        it "shows the access check icon" do
          get registrants_event_path(event)

          expect(response.body).to include("fa-check-circle")
        end
      end

      context "when registrant has a confirmed user without access" do
        let(:person) { create(:person, user: create(:user, :no_basic)) }

        it "offers to give basic access" do
          get registrants_event_path(event)

          expect(response.body).to include("Give basic access")
        end
      end

      context "when registrant has an unconfirmed user without access" do
        let(:person) { create(:person, user: create(:user, :unconfirmed, :no_basic)) }

        it "offers to give basic access" do
          get registrants_event_path(event)

          expect(response.body).to include("Give basic access")
        end
      end

      context "when registrant has no user" do
        let(:person) { create(:person, user: nil, email: "no-user@example.com") }

        it "shows create user link" do
          get registrants_event_path(event)

          expect(response.body).to include("Create user")
        end
      end
    end

    context "payment status column" do
      let(:event) { create(:event, cost_cents: 1000) }

      it "shows the due amount and no paid amount when nothing has been paid" do
        get registrants_event_path(event)

        expect(response.body).to include("$10 due")
        expect(response.body).not_to include("Partial payment")
      end

      it "shows the partial badge when a payment covers part of the cost" do
        payment = create(:payment, person: person, amount_cents: 400, amount_cents_remaining: nil)
        create(:allocation, source: payment, allocatable: registration, amount: 400)

        get registrants_event_path(event)

        expect(response.body).to include("Partial payment · $6 due")
        expect(response.body).not_to include(">Partial payment<")
        expect(response.body).to include("$6 due")
      end

      it "does not show the partial badge when only a scholarship covers part of the cost" do
        scholarship = create(:scholarship, recipient: person, tasks_completed: true, amount_cents: 400)
        create(:allocation, source: scholarship, allocatable: registration, amount: 400)

        get registrants_event_path(event)

        expect(response.body).to include("$6 due")
        expect(response.body).not_to include("Partial payment")
      end

      it "shows Paid when paid in full" do
        payment = create(:payment, person: person, amount_cents: 1000, amount_cents_remaining: nil)
        create(:allocation, source: payment, allocatable: registration, amount: 1000)

        get registrants_event_path(event)

        expect(response.body).to include(">Paid</span>")
      end

      it "shows a Discounted chip when a discount leaves a balance due" do
        discount = Discount.create!(amount_cents: 400)
        create(:allocation, source: discount, allocatable: registration, amount: 400)

        get registrants_event_path(event)

        expect(response.body).to include("fa-tag")
        expect(response.body).to include("Discounted · $6 due")
        expect(response.body).not_to include(">Discounted<")
        expect(response.body).to include("$6 due")
      end

      it "shows Paid when a discount fully covers the cost" do
        discount = Discount.create!(amount_cents: 1000)
        create(:allocation, source: discount, allocatable: registration, amount: 1000)

        get registrants_event_path(event)

        expect(response.body).to include(">Paid</span>")
        expect(response.body).not_to include(">Discounted<")
      end
    end

    context "registration form icon" do
      let(:reg_form) { create(:form, :standalone, name: "Registration Form") }

      it "shows a blue outline form icon when person submitted the current registration form" do
        create(:event_form, event: event, form: reg_form, role: "registration")
        create(:form_submission, person: person, form: reg_form, event: event)

        get registrants_event_path(event)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('fa-regular fa-file-lines')
        expect(response.body).to include('text-blue-600')
      end

      it "links the icon to the submissions page with a badge counting each registration, even seconds apart" do
        create(:event_form, event: event, form: reg_form, role: "registration")
        2.times { |i| create(:form_submission, person: person, form: reg_form, event: event, role: "registration", created_at: Time.zone.local(2026, 9, 1, 10) + i.seconds) }

        get registrants_event_path(event)

        link = Nokogiri::HTML(response.body).at_css("a[href='#{event_registrant_submissions_path(event, person_id: person.id, return_to: "registrants", event_registration_id: registration.id)}']")
        expect(link).to be_present
        expect(link.text.strip).to eq("2")
      end

      it "counts a registration submitted with its scholarship and CE forms once, with no badge" do
        create(:event_form, event: event, form: reg_form, role: "registration")
        submitted_at = Time.zone.local(2026, 9, 1, 10)
        create(:form_submission, person: person, form: reg_form, event: event, role: "registration", created_at: submitted_at)
        scholarship_form = create(:form)
        ce_form = create(:form)
        create(:event_form, event: event, form: scholarship_form, role: "scholarship")
        create(:event_form, event: event, form: ce_form, role: "continuing_education")
        create(:form_submission, person: person, form: scholarship_form, event: event, role: "scholarship", created_at: submitted_at + 1.second)
        create(:form_submission, person: person, form: ce_form, event: event, role: "continuing_education", created_at: submitted_at + 2.seconds)

        get registrants_event_path(event)

        link = Nokogiri::HTML(response.body).at_css("a[href='#{event_registrant_submissions_path(event, person_id: person.id, return_to: "registrants", event_registration_id: registration.id)}']")
        expect(link).to be_present
        expect(link.text.strip).to be_empty
      end

      it "reserves an empty slot (no icon) when person has not submitted, keeping later icons aligned" do
        create(:event_form, event: event, form: reg_form, role: "registration")

        get registrants_event_path(event)

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include('fa-file-lines')
        expect(response.body).to include('inline-flex w-4 justify-center')
      end

      it "does not show any form icon when event has no forms" do
        get registrants_event_path(event)

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include('fa-file-lines')
      end

      it "shows a transferred-in registrant's pending scholarship request as Requested" do
        source = create(:event_registration, registrant: person, status: "transferred_out", scholarship_requested: true)
        registration.update!(transferred_from_registration: source, scholarship_requested: true)

        get registrants_event_path(event)

        expect(response.body).to include("/scholarships/new?allocatable_sgid=")
      end

      it "shows a transferred-in registrant's answers from the original event in teal" do
        source_event = create(:event, title: "Origin training")
        source = create(:event_registration, event: source_event, registrant: person, status: "transferred_out")
        registration.update!(transferred_from_registration: source)
        create(:event_form, event: source_event, form: reg_form, role: "registration")
        create(:form_submission, person: person, form: reg_form, event: source_event)

        get registrants_event_path(event)

        link = Nokogiri::HTML(response.body).at_css("a[href='#{event_registrant_submissions_path(source_event, person_id: person.id, return_to: "registrants", event_registration_id: registration.id)}']")
        expect(link).to be_present
        expect(link["class"]).to include("text-teal-600")
        expect(link["title"]).to start_with("From the original registration for Origin training")
      end

      it "shows no form icon when the only submission is for a bulk payment form" do
        bulk_payment_form = create(:form, :standalone, name: "Bulk Payment Form")
        create(:event_form, event: event, form: reg_form, role: "registration")
        create(:event_form, event: event, form: bulk_payment_form, role: "bulk_payment")
        create(:form_submission, person: person, form: bulk_payment_form)

        get registrants_event_path(event)

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include('fa-file-lines')
        expect(response.body).to include('inline-flex w-4 justify-center')
      end
    end

    context "scholarship application icon" do
      let(:scholarship_form) { create(:form, :standalone, name: "Scholarship Form") }

      before { create(:event_form, event: event, form: scholarship_form, role: "scholarship") }

      it "shows the scholarship icon when the person submitted the scholarship form" do
        submission = create(:form_submission, person: person, form: scholarship_form, role: "scholarship", event: event)
        create(:form_answer, form_submission: submission)

        get registrants_event_path(event)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("fa-solid fa-hand-holding-heart")
      end

      it "does not show the scholarship icon for a submission with no answers" do
        create(:form_submission, person: person, form: scholarship_form, role: "scholarship")

        get registrants_event_path(event)

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include("fa-hand-holding-heart")
      end

      it "does not show the scholarship icon when the person has no scholarship submission" do
        get registrants_event_path(event)

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include("fa-hand-holding-heart")
      end
    end
  end

  describe "GET /events/:id/registrants with payment and scholarship filters" do
    let(:event) { create(:event, cost_cents: 1_000) }
    let(:paid_person) { create(:person, first_name: "Paid", last_name: "Person") }
    let(:unpaid_person) { create(:person, first_name: "Unpaid", last_name: "Person") }
    let(:scholarship_person) { create(:person, first_name: "Scholar", last_name: "Person") }

    let!(:paid_reg) do
      reg = create(:event_registration, event: event, registrant: paid_person)
      create(:allocation, source: create(:payment, amount_cents: 1_000, amount_cents_remaining: 1_000),
                          allocatable: reg, amount: 1_000)
      reg
    end
    let!(:unpaid_reg) { create(:event_registration, event: event, registrant: unpaid_person) }
    let(:pending_scholarship_person) { create(:person, first_name: "Pending", last_name: "Person") }
    let!(:scholarship_reg) do
      reg = create(:event_registration, event: event, registrant: scholarship_person)
      scholarship = create(:scholarship, recipient: scholarship_person, tasks_completed: true, amount_cents: 1_000)
      create(:allocation, source: scholarship, allocatable: reg, amount: 1_000)
      reg
    end
    let!(:pending_scholarship_reg) do
      reg = create(:event_registration, event: event, registrant: pending_scholarship_person)
      scholarship = create(:scholarship, recipient: pending_scholarship_person, tasks_completed: false, amount_cents: 500)
      create(:allocation, source: scholarship, allocatable: reg, amount: 500)
      reg
    end

    before { sign_in admin }

    it "filters to paid-in-full registrants" do
      get registrants_event_path(event, payment_status: "paid")
      expect(response.body).to include("Paid Person")
      expect(response.body).to include("Scholar Person")
      expect(response.body).not_to include("Unpaid Person")
    end

    it "filters to not-paid-in-full registrants" do
      get registrants_event_path(event, payment_status: "unpaid")
      expect(response.body).to include("Unpaid Person")
      expect(response.body).not_to include("Paid Person")
    end

    it "filters to all scholarship recipients" do
      get registrants_event_path(event, scholarship: "yes")
      expect(response.body).to include("Scholar Person")
      expect(response.body).to include("Pending Person")
      expect(response.body).not_to include("Paid Person")
      expect(response.body).not_to include("Unpaid Person")
    end

    it "filters to recipients whose tasks are complete" do
      get registrants_event_path(event, scholarship: "complete")
      expect(response.body).to include("Scholar Person")
      expect(response.body).not_to include("Pending Person")
    end

    it "filters to recipients whose tasks are not complete" do
      get registrants_event_path(event, scholarship: "incomplete")
      expect(response.body).to include("Pending Person")
      expect(response.body).not_to include("Scholar Person")
    end
  end

  describe "GET /events/:id/registrants with the CE status filter" do
    let(:event) { offer_ce!(create(:event, cost_cents: 1_000)) }
    let(:paid_person) { create(:person, first_name: "Paid", last_name: "Person") }
    let(:needs_person) { create(:person, first_name: "Needs", last_name: "License") }
    let(:none_person) { create(:person, first_name: "Noce", last_name: "Person") }

    # Known license, fully paid.
    let!(:paid_reg) do
      reg = create(:event_registration, event: event, registrant: paid_person)
      cer = create(:continuing_education_registration, event_registration: reg, cost_cents: 15_000)
      create(:allocation, source: create(:payment, amount_cents: 15_000, amount_cents_remaining: 15_000),
                          allocatable: cer, amount: 15_000)
      reg
    end
    # CE registration sitting on a placeholder (numberless) license.
    let!(:needs_reg) do
      reg = create(:event_registration, event: event, registrant: needs_person)
      create(:continuing_education_registration, event_registration: reg, cost_cents: 15_000,
        professional_license: create(:professional_license, :placeholder, person: needs_person))
      reg
    end
    # No CE registration.
    let!(:none_reg) { create(:event_registration, event: event, registrant: none_person) }

    before { sign_in admin }

    it "shows the CE status column and filter when the event offers CE" do
      get registrants_event_path(event)
      expect(response.body).to include("CE status")
      expect(response.body).to include('data-column-toggle-group-value="ce"')
    end

    it "renders the CE status column on by default, with a toggle to hide it" do
      get registrants_event_path(event)
      # CE column markers render visible (no `hidden` class) since the toggle defaults on…
      expect(response.body).to include('data-column-toggle-col="ce"')
      expect(response.body).not_to match(/class="[^"]*\bhidden\b[^"]*"[^>]*data-column-toggle-col="ce"/)
      # …and the toggle switch shows its on-state.
      expect(response.body).to include('data-column-toggle-group-value="ce"')
    end

    it "filters to CE registrations not yet paid" do
      get registrants_event_path(event, ce_status: "requested")
      expect(response.body).to include("Needs License")
      expect(response.body).not_to include("Paid Person")
      expect(response.body).not_to include("Noce Person")
    end

    it "filters to CE registrations on a placeholder license" do
      get registrants_event_path(event, ce_status: "needs_license")
      expect(response.body).to include("Needs License")
      expect(response.body).not_to include("Paid Person")
    end

    it "filters to paid CE registrations" do
      get registrants_event_path(event, ce_status: "paid")
      expect(response.body).to include("Paid Person")
      expect(response.body).not_to include("Needs License")
    end

    it "does not crash on an invalid ce_status" do
      get registrants_event_path(event, ce_status: "bogus")
      expect(response).to have_http_status(:ok)
    end

    it "hides CE entirely when the event does not offer CE" do
      plain_event = create(:event)
      create(:event_registration, event: plain_event)
      get registrants_event_path(plain_event)
      expect(response.body).not_to include("CE status")
    end

    it "includes a CE status column in the CSV export" do
      get registrants_event_path(event, format: :csv)
      expect(response.body).to include("CE status")
      expect(response.body).to include("Needs license")
    end

    # Every cell the exports read is preloaded, so a bigger roster costs no more
    # queries than a small one. Guards the CE, scholarship, payment and phone
    # columns, each of which used to query per row.
    %i[registrants onboarding].each do |action|
      it "exports the #{action} CSV without querying per registrant" do
        path = public_send(:"#{action}_event_path", event, format: :csv)
        add_ce_registrant(event)
        get path # warm up: the first request of a session also loads the signed-in user
        baseline = query_count { get path }
        3.times { add_ce_registrant(event) }

        expect(query_count { get path }).to eq(baseline)
      end
    end
  end

  describe "GET /events/:id/registrants CE status column states" do
    let(:event) { offer_ce!(create(:event, cost_cents: 1_000)) }
    let(:person) { create(:person, first_name: "Cee", last_name: "Ee") }

    before { sign_in admin }

    # The CE chip is the only content of the CE column cell, so its squished text
    # is the chip label (the trailing link arrow icon contributes no text).
    def ce_chip_text
      Nokogiri::HTML(response.body).at_css('td[data-column-toggle-col="ce"]')&.text&.squish
    end

    it "shows Create when no CE registration exists" do
      create(:event_registration, event: event, registrant: person)
      get registrants_event_path(event)
      expect(ce_chip_text).to eq("Create")
    end

    it "shows Needs license # once a CE record exists without a license number" do
      reg = create(:event_registration, event: event, registrant: person)
      create(:continuing_education_registration, event_registration: reg,
        professional_license: create(:professional_license, :placeholder, person: person))
      get registrants_event_path(event)
      expect(ce_chip_text).to eq("Needs license #")
    end

    it "shows the balance due once a license is on file but the CE balance is unpaid" do
      reg = create(:event_registration, event: event, registrant: person)
      create(:continuing_education_registration, event_registration: reg, cost_cents: 15_000,
        professional_license: create(:professional_license, person: person))
      get registrants_event_path(event)
      expect(ce_chip_text).to eq("$150 due")
    end

    it "shows Approved when the CE balance is paid but the certificate isn't issued" do
      reg = create(:event_registration, event: event, registrant: person)
      cer = create(:continuing_education_registration, event_registration: reg, cost_cents: 15_000,
        professional_license: create(:professional_license, person: person))
      create(:allocation, source: create(:payment, amount_cents: 15_000, amount_cents_remaining: 15_000),
        allocatable: cer, amount: 15_000)
      get registrants_event_path(event)
      expect(ce_chip_text).to eq("Approved")
    end

    it "shows Issued once the CE certificate has been delivered" do
      reg = create(:event_registration, event: event, registrant: person)
      cer = create(:continuing_education_registration, event_registration: reg, cost_cents: 15_000,
        professional_license: create(:professional_license, person: person))
      create(:allocation, source: create(:payment, amount_cents: 15_000, amount_cents_remaining: 15_000),
        allocatable: cer, amount: 15_000)
      cer.mark_certificate_sent!
      get registrants_event_path(event)
      expect(ce_chip_text).to eq("Issued")
    end
  end

  describe "GET /events/:id/registrants with state and county filters" do
    let(:ca_person) { create(:person, first_name: "Cali", last_name: "Person") }
    let(:ny_person) { create(:person, first_name: "York", last_name: "Person") }
    # Same county name ("Kings") in a different state, to prove disambiguation.
    let(:ca_kings_person) { create(:person, first_name: "Caliking", last_name: "Person") }

    let!(:ca_reg) { create(:event_registration, event: event, registrant: ca_person) }
    let!(:ny_reg) { create(:event_registration, event: event, registrant: ny_person) }
    let!(:ca_kings_reg) { create(:event_registration, event: event, registrant: ca_kings_person) }

    before do
      { ca_reg => [ "CA", "Los Angeles" ], ny_reg => [ "NY", "Kings" ], ca_kings_reg => [ "CA", "Kings" ] }.each do |registration, (state, county)|
        organization = create(:organization)
        create(:address, addressable: organization, state:, county:)
        create(:affiliation, person: registration.registrant, organization:)
      end
      sign_in admin
    end

    it "filters registrants by state" do
      get registrants_event_path(event, state: "CA")
      expect(response.body).to include("Cali Person")
      expect(response.body).not_to include("York Person")
    end

    it "filters registrants by a state-scoped county value" do
      get registrants_event_path(event, county: "NY|Kings")
      expect(response.body).to include("York Person")
      expect(response.body).not_to include("Cali Person")
      expect(response.body).not_to include("Caliking Person")
    end

    it "filters registrants by a hyphenated registrant id list" do
      get registrants_event_path(event, registrant_ids: ca_person.id.to_s)
      expect(response.body).to include("Cali Person")
      expect(response.body).not_to include("York Person")
    end

    it "filters registrants by sector" do
      sector = create(:sector)
      create(:sectorable_item, sector: sector, sectorable: ca_person)

      get registrants_event_path(event, sector: sector.id)
      expect(response.body).to include("Cali Person")
      expect(response.body).not_to include("York Person")
    end
  end

  describe "GET /events/:id/onboarding" do
    let(:person) { create(:person, first_name: "Onboard", last_name: "Ready") }
    let!(:registration) { create(:event_registration, event: event, registrant: person) }

    before do
      offer_ce!(event)
      sign_in admin
    end

    # Each row's program-status badge classifies its linked orgs via
    # Organization#facilitator_status_on, which filters the loaded association —
    # so without the preload that's a query per org, each pulling every
    # affiliation row. Guards the same N+1 the roster/attendees/recipients
    # breakdowns already guard.
    it "classifies program status without a query per linked organization" do
      3.times do
        registrant = create(:person)
        reg = create(:event_registration, event: event, registrant: registrant)
        org = create(:organization)
        create(:affiliation, organization: org, person: registrant, type: "facilitator", start_date: 1.year.ago)
        reg.event_registration_organizations.create!(organization: org)
      end

      affiliation_queries = 0
      counter = ->(_name, _start, _finish, _id, payload) do
        affiliation_queries += 1 if payload[:sql].to_s.include?("FROM `affiliations`")
      end
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
        get onboarding_event_path(event)
      end

      expect(response).to have_http_status(:ok)
      # Orgs' and registrants' affiliations each preloaded in one query — a small
      # constant, not one per org.
      expect(affiliation_queries).to be <= 3
    end

    it "renders the onboarding matrix with the checklist columns" do
      get onboarding_event_path(event)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Onboarding")
      expect(response.body).to include("Mailchimp")
      expect(response.body).to include("CMS")
      expect(response.body).to include("License #")
      expect(response.body).to include("Event attendance")
      expect(response.body).to include("Onboard")
    end

    it "shows a transferred-in recipient's award from the original registration, not Requested" do
      source = create(:event_registration, registrant: registration.registrant, status: "transferred_out", scholarship_requested: true)
      create(:allocation, source: create(:scholarship, recipient: source.registrant, amount_cents: 4_200), allocatable: source, amount: 1)
      registration.update!(transferred_from_registration: source, scholarship_requested: true)

      get onboarding_event_path(event)

      expect(response.body).to include("$42")
      expect(response.body).not_to include("/scholarships/new?allocatable_sgid=")
    end

    it "offers a Create scholarship link when the registrant has none" do
      get onboarding_event_path(event)

      expect(response.body).to include("Create")
      # SGID carries an expiry, so assert the stable parts of the new-scholarship link.
      expect(response.body).to include("/scholarships/new?allocatable_sgid=")
      expect(response.body).to include("return_to=onboarding")
    end

    it "shows separately sortable first name, last name, and email columns" do
      get onboarding_event_path(event)

      # Three distinct sortable headers plus the registrant's split name + email.
      expect(response.body).to match(/First\s*<span data-sort-indicator/)
      expect(response.body).to match(/Last\s*<span data-sort-indicator/)
      expect(response.body).to match(/Email\s*<span data-sort-indicator/)
      expect(response.body).to include("Ready")
      expect(response.body).to include(person.preferred_email)
    end

    it "wires up click-to-sort on the matrix" do
      get onboarding_event_path(event)

      expect(response.body).to include('data-controller="table-sort"')
      expect(response.body).to include('data-table-sort-target="body"')
      expect(response.body).to include('data-table-sort-target="header"')
    end

    it "gives each row a stable anchor id and highlights the requested one" do
      get onboarding_event_path(event, highlight: registration.id)

      expect(response.body).to include("id=\"onboarding-row-#{registration.id}\"")
      expect(response.body).to include("ring-yellow-500")
    end

    it "shows an Onboarding back-link to the row on registration edit" do
      get edit_event_registration_path(registration, return_to: "onboarding")

      expect(response.body).to include("onboarding-row-#{registration.id}")
      expect(response.body).to include("highlight=#{registration.id}")
    end

    it "exports the matrix as CSV" do
      get onboarding_event_path(event, format: :csv)

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("text/csv")
      expect(response.body).to include("First name,Last name,Email")
      expect(response.body).to include("Mailchimp")
      expect(response.body).to include("CE requested,CE hours,CE amount,CE paid,Other transfer registration CE paid,CE due,CE license")
      expect(response.body).to include("Portal user status,Portal access")
      expect(response.body).to include("Comments,Flagged comments")
      expect(response.body).to include("Ready")

      # Header and data rows must have matching column counts (no misalignment).
      rows = CSV.parse(response.body)
      expect(rows.length).to be > 1
      rows[1..].each { |data_row| expect(data_row.length).to eq(rows.first.length) }
    end

    it "fills a survey column from the registrant's submission, in the page and the CSV" do
      event.update!(facilitator_training: true)
      day_1 = create(:form, role: "day_1_survey")
      create(:registration_ticket_callout, :hidden, event:, forms: [ day_1, create(:form, role: "post_event_survey") ])
      create(:form_submission, form: day_1, event:, person:, created_at: Time.zone.local(2026, 10, 30, 15))

      get onboarding_event_path(event)

      expect(response.body).to include("Day 1 survey")
      expect(response.body).to include("Attendee survey")
      expect(response.body).to include("Oct 30")

      get onboarding_event_path(event, format: :csv)

      rows = CSV.parse(response.body, headers: true)
      expect(rows.first["Day 1 survey"]).to eq("2026-10-30")
      expect(rows.first["Attendee survey"]).to eq("")
    end

    it "fills an anonymous survey column from the registrant's completion" do
      event.update!(facilitator_training: true)
      day_1 = create(:form, role: "day_1_survey", anonymous: true)
      create(:registration_ticket_callout, :hidden, event:, form: day_1)
      create(:form_completion, form: day_1, event:, person:, completed_on: Date.new(2026, 10, 30))

      get onboarding_event_path(event)

      expect(response.body).to include("Oct 30")
    end

    it "shows registration comments joined by ::: linked to the comments section" do
      create(:comment, commentable: registration, body: "First note")
      create(:comment, commentable: registration, body: "Second note")

      get onboarding_event_path(event)

      expect(response.body).to include("Second note ::: First note").or include("First note ::: Second note")
      expect(response.body).to include("#comments-section")
    end

    it "renders registrants with payment and grant-funded scholarship allocations" do
      paid_event = create(:event, cost_cents: 2_000)
      paid_reg = create(:event_registration, event: paid_event, registrant: person)
      payment = create(:payment, amount_cents: 500, amount_cents_remaining: nil)
      create(:allocation, source: payment, allocatable: paid_reg, amount: 500)
      grant = create(:grant, name: "Helping Fund")
      scholarship = create(:scholarship, recipient: person, grant: grant, amount_cents: 1_500)
      create(:allocation, source: scholarship, allocatable: paid_reg, amount: 1_500)

      get onboarding_event_path(paid_event)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Helping Fund")
    end

    it "reports Paid amount as payments only, not scholarship coverage" do
      paid_event = create(:event, cost_cents: 2_000)
      paid_reg = create(:event_registration, event: paid_event, registrant: person)
      payment = create(:payment, amount_cents: 500, amount_cents_remaining: nil)
      create(:allocation, source: payment, allocatable: paid_reg, amount: 500)
      scholarship = create(:scholarship, recipient: person, amount_cents: 1_500)
      create(:allocation, source: scholarship, allocatable: paid_reg, amount: 1_500)

      get onboarding_event_path(paid_event, format: :csv)

      row = CSV.parse(response.body).find { |r| r[1] == person.last_name }
      headers = CSV.parse(response.body).first
      paid_amount = row[headers.index("Paid amount")]
      scholarship_amount = row[headers.index("Scholarship amount")]

      expect(paid_amount).to eq("$5")        # the $5 payment, NOT the $15 scholarship
      expect(scholarship_amount).to eq("$15")
    end

    it "shows a transferred-in recipient's grant and tasks from the original registration's award, with its dollars left there" do
      old_event = create(:event, cost_cents: 10_000)
      new_event = create(:event, cost_cents: 10_000)
      source = create(:event_registration, event: old_event, registrant: person, status: "transferred_out")
      create(:event_registration, event: new_event, registrant: person, transferred_from_registration: source)
      scholarship = create(:scholarship, recipient: person, grant: create(:grant, name: "Helping Fund"), amount_cents: 4_000, tasks_completed: true)
      create(:allocation, source: scholarship, allocatable: source, amount: 4_000)

      get onboarding_event_path(new_event, format: :csv)

      row = CSV.parse(response.body, headers: true).find { |r| r["Last name"] == person.last_name }
      columns = [ "Scholarship amount", "Scholarship grant", "Scholarship tasks completed", "Other transfer registration scholarship" ]
      expect(row.to_h.values_at(*columns)).to eq([ "", "Helping Fund", "Yes", "$40" ])
    end

    it "shows a transferred-in registration's own payments and discounts, with fees due across the transfer" do
      old_event = create(:event, cost_cents: 10_000)
      new_event = create(:event, cost_cents: 10_000)
      source = create(:event_registration, event: old_event, registrant: person, status: "transferred_out")
      incoming = create(:event_registration, event: new_event, registrant: person, transferred_from_registration: source)
      create(:allocation, source: create(:payment, amount_cents: 5_000, amount_cents_remaining: nil), allocatable: source, amount: 5_000)
      create(:allocation, source: create(:discount, amount_cents: 2_000), allocatable: source, amount: 2_000)
      create(:allocation, source: create(:payment, amount_cents: 1_000, amount_cents_remaining: nil), allocatable: incoming, amount: 1_000)

      get onboarding_event_path(new_event, format: :csv)

      row = CSV.parse(response.body, headers: true).find { |r| r["Last name"] == person.last_name }
      other = [ "Other transfer registration total", "Other transfer registration paid", "Other transfer registration discounted" ]
      expect(row.to_h.values_at("Fees due", "Paid amount", "Discounted amount", *other)).to eq([ "$20", "$10", "", "$70", "$50", "$20" ])
    end

    it "reports CE paid and CE due from CE payments" do
      ce = create(:continuing_education_registration, event_registration: registration, cost_cents: 6_000)
      create(:allocation, source: create(:payment, amount_cents: 5_000, amount_cents_remaining: 5_000),
                          allocatable: ce, amount: 5_000)

      get onboarding_event_path(event, format: :csv)

      rows = CSV.parse(response.body)
      headers = rows.first
      row = rows.find { |r| r[1] == person.last_name }

      expect(row[headers.index("CE paid")]).to eq("$50")   # $50 collected
      expect(row[headers.index("CE due")]).to eq("$10")    # $10 still owed
    end

    it "redirects a non-admin" do
      sign_in user
      get onboarding_event_path(event)

      expect(response).to redirect_to(root_path)
    end
  end

  describe "PATCH /event_registrations/:id/update_onboarding" do
    let(:registration) { create(:event_registration, event: event) }

    before { sign_in admin }

    it "creates an audited completion row when a checklist step is checked" do
      expect {
        patch update_onboarding_event_registration_path(registration),
              params: { field: "set_up_in_mailchimp", value: "1" },
              as: :turbo_stream
      }.to change { registration.checklist_completions.where(step: "set_up_in_mailchimp").count }.by(1)

      completion = registration.checklist_completions.find_by(step: "set_up_in_mailchimp")
      expect(completion.completed_by).to eq(admin)
      expect(completion.completed_at).to be_present
    end

    it "removes the completion row when a checklist step is unchecked" do
      create(:event_registration_checklist_completion, event_registration: registration, step: "set_up_in_mailchimp")

      expect {
        patch update_onboarding_event_registration_path(registration),
              params: { field: "set_up_in_mailchimp", value: "0" },
              as: :turbo_stream
      }.to change { registration.checklist_completions.where(step: "set_up_in_mailchimp").count }.by(-1)
    end

    it "toggles a day-attendance boolean" do
      patch update_onboarding_event_registration_path(registration),
            params: { field: "completed_day_1", value: "1" },
            as: :turbo_stream

      expect(registration.reload.completed_day_1).to be(true)
    end

    it "saves a fee note" do
      patch update_onboarding_event_registration_path(registration),
            params: { field: "fee_note", value: "PAID FOR TAC261" },
            as: :turbo_stream

      expect(registration.reload.fee_note).to eq("PAID FOR TAC261")
    end


    it "rejects an unknown field" do
      patch update_onboarding_event_registration_path(registration),
            params: { field: "drop_table", value: "1" },
            as: :turbo_stream

      expect(response).to have_http_status(:unprocessable_content)
    end

    it "redirects a non-admin without changing anything" do
      sign_in user
      expect {
        patch update_onboarding_event_registration_path(registration),
              params: { field: "set_up_in_mailchimp", value: "1" }
      }.not_to change(EventRegistrationChecklistCompletion, :count)

      expect(response).to redirect_to(root_path)
    end
  end

  describe "GET /events/:id/dashboard" do
    let(:event) { create(:event, cost_cents: 10_000) }
    let(:person) { create(:person) }
    let(:organization) { create(:organization, name: "Overview Org") }
    let!(:registration) do
      create(:affiliation, person: person, organization: organization)
      create(:event_registration, event: event, registrant: person, status: "registered")
    end

    context "as admin" do
      before { sign_in admin }

      it "lists event staff under the registrants with a staff total" do
        create(:event_staff, event: event, person: create(:person, first_name: "Stella", last_name: "Staffer"), title: "Host")

        get dashboard_event_path(event)

        page = Capybara.string(response.body)
        staff_href = registrants_event_path(event, anchor: "event-staff")
        expect(page).to have_link("1 event staff", href: staff_href)
        expect(page).to have_link("Stella Staffer", href: staff_href, visible: :all)
      end

      it "names the event in the header by its full title, with the abbreviation on its own row" do
        event.update!(title: "Online Facilitator Training", abbreviation: "ODT2024")

        get dashboard_event_path(event)

        page = Capybara.string(response.body)
        expect(page).to have_css("p", exact_text: "ODT2024")
        expect(page).to have_link("Online Facilitator Training", href: edit_event_path(event))
      end

      it "charts sign-ups by month, and on-demand completions by the month marked attended too" do
        get dashboard_event_path(event)
        expect(response.body).to include("Sign-ups by month")
        expect(response.body).not_to include("Completions by month")

        event.update!(on_demand: true)
        registration.update_columns(status: "attended", marked_attended_on: Date.new(2026, 3, 3))
        get dashboard_event_path(event)
        expect(response.body).to include("Sign-ups by month", "Completions by month marked attended", "Mar 2026: 1")
      end

      it "renders the dashboard with registrant count and organizations" do
        get dashboard_event_path(event)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Dashboard")
        expect(response.body).to include("Overview Org")
      end

      it "shows reg fees paid apart from CE fees paid beside the all-sources grand total" do
        create(:allocation, source: create(:payment, amount_cents: 4_000, amount_cents_remaining: 4_000),
                            allocatable: registration, amount: 4_000)
        ce = create(:continuing_education_registration, event_registration: registration, cost_cents: 1_500)
        create(:allocation, source: create(:payment, amount_cents: 1_500, amount_cents_remaining: 1_500),
                            allocatable: ce, amount: 1_500)

        get dashboard_event_path(event)

        page = Capybara.string(response.body)
        expect(response.body).to include("all sources, incl. scholarships + CE")
        expect(page).to have_css("span", exact_text: "Reg fees paid $40", normalize_ws: true)
        expect(page).to have_css("span", exact_text: "CE fees paid $15", normalize_ws: true)
        expect(page).to have_css("span", exact_text: "Fees collected $55", normalize_ws: true)
      end

      it "lists a transferred-out registrant beside the money left on this event" do
        moved = create(:person, first_name: "Moved", last_name: "Registrant")
        transferred = create(:event_registration, event: event, registrant: moved, status: "transferred_out")
        create(:allocation, source: create(:payment, amount_cents: 6_000, amount_cents_remaining: 6_000),
                            allocatable: transferred, amount: 6_000)

        get dashboard_event_path(event)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Moved Registrant")
        expect(response.body).to include("$60")
      end

      it "shows the money cards on a free event carrying a transferred-in balance" do
        free_event = create(:event, cost_cents: 0)
        source = create(:event_registration, event: event, registrant: create(:person), status: "transferred_out")
        create(:event_registration, event: free_event, registrant: source.registrant, status: "registered",
          transferred_from_registration: source)

        get dashboard_event_path(free_event)

        expect(response.body).not_to include("Free event")
        expect(response.body).to include("$100")
      end

      it "drills the active/inactive counts into the matching status filter, not a registrant_ids list" do
        create(:event_registration, event: event, registrant: create(:person), status: "cancelled")

        get dashboard_event_path(event)

        page = Capybara.string(response.body)
        expect(page).to have_link(href: registrants_event_path(event, status_filter: "active"), visible: :all)
        expect(page).to have_link(href: registrants_event_path(event, status_filter: "inactive"), visible: :all)
      end

      it "flags registrations with no organization linked via an unlinked badge" do
        get dashboard_event_path(event)

        page = Capybara.string(response.body)
        expect(page).to have_link("1 unlinked", href: registrants_event_path(event, org_status: "unlinked"), visible: :all)
      end

      it "omits the unlinked badge when every registration has an organization linked" do
        create(:event_registration_organization, event_registration: registration)

        get dashboard_event_path(event)

        expect(response.body).not_to include("unlinked")
      end

      it "flags an ended event's still-registered registrants via a to-fix badge" do
        training = create(:event, :ended)
        create(:event_registration, event: training, status: "registered")
        create(:event_registration, event: training, status: "no_show")
        create(:event_registration, event: training, status: "incomplete_attendance")

        get dashboard_event_path(training)

        page = Capybara.string(response.body)
        expect(page).to have_link("2 to fix",
                                  href: registrants_event_path(training, attendance_status: "to_fix"),
                                  visible: :all)
      end

      it "omits the to-fix badge before the event ends" do
        get dashboard_event_path(event)

        expect(response.body).not_to include("to fix")
      end

      it "drills the CE card into the registrants filtered to continuing education" do
        create(:continuing_education_registration, event_registration: registration, cost_cents: 6_000)

        get dashboard_event_path(event)

        page = Capybara.string(response.body)
        expect(page).to have_link(href: registrants_event_path(event, ce_status: "registered"), visible: :all)
      end

      it "lists a partial CE payer under Paid, tagged partial, so the names add up to the paid amount" do
        partial_payer = create(:person, first_name: "Partia", last_name: "Payer")
        partial_reg = create(:event_registration, event: event, registrant: partial_payer, status: "registered")
        ce = create(:continuing_education_registration, event_registration: partial_reg, cost_cents: 24_000)
        create(:allocation, source: create(:payment, amount_cents: 12_000, amount_cents_remaining: 12_000),
                            allocatable: ce, amount: 12_000)

        get dashboard_event_path(event)

        paid_row = Capybara.string(response.body).find("details[class~='group/row']", text: /Paid\s+\+ 1 partial\s+\$120/, visible: :all)
        expect(paid_row).to have_text(:all, "Partia Payer")
        expect(paid_row).to have_text(:all, "partial")
      end

      it "shows a program status badge next to each organization, hovering to explain it" do
        get dashboard_event_path(event)

        # The org list lives inside a collapsed <details>, so match hidden nodes too.
        page = Capybara.string(response.body)
        badge = page.all("span", text: "N", visible: :all).find { |node| node[:title]&.start_with?("New as of") }
        expect(badge).to be_present
        expect(badge[:title]).to include("event start date")
      end

      it "renders the payments section with totals for a paid event" do
        create(:allocation, source: create(:payment, amount_cents: 6_000, amount_cents_remaining: 6_000),
                            allocatable: registration, amount: 6_000)

        get dashboard_event_path(event)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Registration fees")
        expect(response.body).to include("CE fees")
        expect(response.body).to include("Paid")
        expect(response.body).to include("$60")
      end

      it "badges denied CE on the CE card, linking to the denied registrants" do
        ce = create(:continuing_education_registration, event_registration: registration)

        get dashboard_event_path(event)
        expect(Capybara.string(response.body)).to have_no_link(href: registrants_event_path(event, ce_status: "denied"), visible: :all)

        ce.update!(denied_at: Time.current)
        get dashboard_event_path(event)

        expect(Capybara.string(response.body)).to have_link("1 denied",
          href: registrants_event_path(event, ce_status: "denied"), visible: :all)
      end

      it "badges CE unpaid past the payment deadline, linking to the lapsed registrants" do
        create(:continuing_education_registration, event_registration: registration, cost_cents: 5_000)
        event.update!(ce_payment_due_deadline: 1.day.ago)

        get dashboard_event_path(event)

        expect(Capybara.string(response.body)).to have_link("1 lapsed",
          href: registrants_event_path(event, ce_status: "lapsed"), visible: :all)
      end

      it "shows unallocated bulk payments in the equation, linking to the bulk payments page" do
        bulk_form = create(:form)
        create(:event_form, event: event, form: bulk_form, role: "bulk_payment")
        submission = create(:form_submission, person: person, form: bulk_form, event: event, role: "bulk_payment")
        create(:payment, person: person, form_submission: submission,
               amount_cents: 5_000, amount_cents_remaining: 5_000)

        get dashboard_event_path(event)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Unallocated bulk payments")
        expect(response.body).to include(bulk_payments_event_path(event))
      end

      it "shows the bulk payments term at zero when nothing is unallocated" do
        get dashboard_event_path(event)

        expect(response.body).not_to include("Unallocated bulk payments")
        expect(response.body).to include("Bulk payments")
        expect(response.body).to include(bulk_payments_event_path(event))
      end

      # The Forms dropdown (app/views/events/_form_actions_menu.html.erb) shows a
      # link per public-facing form, gated by the event's form settings, and
      # prefixes each label with "Public" when public registration is enabled.
      describe "Forms dropdown" do
        it "renders the menu with an Edit form settings link to the edit form-settings section" do
          create(:event_form, event: event, form: create(:form), role: "registration")

          get dashboard_event_path(event)

          expect(response.body).to include("Forms")
          expect(response.body).to include("Edit form settings")
          expect(response.body).to include(edit_event_path(event, anchor: "registration_form_section"))
        end

        context "registration link" do
          it "is hidden when no registration form is selected" do
            get dashboard_event_path(event)
            expect(response.body).not_to include("Registration form")
            expect(response.body).not_to include("Public registration form")
          end

          it "shows 'Registration form' when a form is selected and public registration is off" do
            create(:event_form, event: event, form: create(:form), role: "registration")

            get dashboard_event_path(event)

            expect(response.body).to include("Registration form")
            expect(response.body).not_to include("Public registration form")
          end

          it "shows 'Public registration form' when public registration is enabled" do
            create(:event_form, event: event, form: create(:form), role: "registration")
            event.update!(public_registration_enabled: true)

            get dashboard_event_path(event)

            expect(response.body).to include("Public registration form")
          end
        end

        context "scholarship and bulk payment links" do
          before do
            create(:event_form, event: event, form: create(:form), role: "scholarship")
            create(:event_form, event: event, form: create(:form), role: "bulk_payment")
          end

          it "shows them on a paid event" do
            get dashboard_event_path(event)

            expect(response.body).to include("Scholarship form")
            expect(response.body).to include("Bulk payment form")
          end

          it "hides them on a free event" do
            free_event = create(:event, cost_cents: 0)
            create(:event_form, event: free_event, form: create(:form), role: "scholarship")
            create(:event_form, event: free_event, form: create(:form), role: "bulk_payment")

            get dashboard_event_path(free_event)

            expect(response.body).not_to include("Scholarship form")
            expect(response.body).not_to include("Bulk payment form")
          end

          it "prefixes them with Public when public registration is enabled" do
            create(:event_form, event: event, form: create(:form), role: "registration")
            event.update!(public_registration_enabled: true)

            get dashboard_event_path(event)

            expect(response.body).to include("Public scholarship form")
            expect(response.body).to include("Public bulk payment form")
          end
        end
      end

      it "renders the attendance breakdown with per-status drill-down links" do
        create(:event_registration, event: event, registrant: create(:person), status: "attended")
        create(:event_registration, event: event, registrant: create(:person), status: "no_show")
        create(:event_registration, event: event, registrant: create(:person), status: "cancelled")
        # A transferred-in registrant: registered here, back-linked to a source.
        source = create(:event_registration, status: "transferred_out")
        create(:event_registration, event: event, registrant: create(:person), status: "registered", transferred_from_registration: source)

        get dashboard_event_path(event)

        page = Capybara.string(response.body)
        expect(page).to have_text("Attended", normalize_ws: true)
        expect(page).to have_text("Transferred in", normalize_ws: true)
        # Every row (real statuses plus the FK-backed transferred_in) drills into
        # the roster filtered to it.
        %w[ attended no_show registered cancelled transferred_out transferred_in incomplete_attendance ].each do |status|
          expect(page).to have_link(href: registrants_event_path(event, attendance_status: status), visible: :all)
        end
      end
    end

    context "as non-admin non-owner" do
      before { sign_in user }

      it "redirects" do
        get dashboard_event_path(event)
        expect(response).to redirect_to(root_path)
      end
    end
  end

  describe "GET /events/:id/roster" do
    let(:owner) { create(:user) }
    let(:owned_event) { create(:event, created_by: owner) }
    let(:person) { create(:person, first_name: "Ada", last_name: "Lovelace") }
    let(:organization) { create(:organization, name: "Roster Org") }
    let!(:registration) do
      create(:affiliation, person: person, organization: organization)
      create(:event_registration, event: owned_event, registrant: person, status: "registered")
    end

    # The demographic charts load into their own lazy Turbo frame, so every
    # breakdown assertion asks for the page with that frame's header. The stat bar
    # and the registrant table come back on the plain request.
    let(:charts_headers) { { "Turbo-Frame" => "event_roster_charts" } }

    context "authorization" do
      it "is visible to the event owner" do
        sign_in owner
        get roster_event_path(owned_event)
        expect(response).to have_http_status(:ok)
      end

      it "redirects a non-owner non-admin" do
        sign_in user
        get roster_event_path(owned_event)
        expect(response).to redirect_to(root_path)
      end

      it "logs an Ahoy page-view event" do
        sign_in admin
        expect(Analytics::AhoyTracker).to receive(:track_event).with(anything, "view.events.roster", { event_id: owned_event.id })
        get roster_event_path(owned_event)
      end
    end

    context "as admin" do
      before { sign_in admin }

      describe "the page shell and registrant table" do
        it "renders the registrant roster with names and program" do
          get roster_event_path(owned_event)

          expect(response).to have_http_status(:ok)
          expect(response.body).to include("Roster")
          expect(response.body).to include("Ada")
          expect(response.body).to include("Lovelace")
          expect(response.body).to include("Roster Org")
        end

        # A partial attendance holds this event's scholarship and paid its fees,
        # so it stays in the roster's population — dropping it would pull that money
        # out of the page's totals. "Completed the training" is a separate figure;
        # here the header just names how many of the registrants were partial.
        it "keeps partial attendance in the roster and names it in the header" do
          partial = create(:person, first_name: "Zed", last_name: "Zulu")
          create(:event_registration, event: owned_event, registrant: partial, status: "incomplete_attendance")

          get roster_event_path(owned_event)

          expect(response.body).to include("Lovelace")
          expect(response.body).to include("Zulu")
          expect(response.body).to include("2 active registrants (1 with partial attendance)")
        end

        it "leaves a partial attendance that transferred out off the roster and its header count" do
          left = create(:person, first_name: "Zed", last_name: "Zulu")
          create(:event_registration, event: owned_event, registrant: left, status: "incomplete_attendance")
            .update!(status: "transferred_out")

          get roster_event_path(owned_event)

          expect(response.body).to include("1 active registrant")
          expect(response.body).not_to include("Zulu")
          expect(response.body).not_to include("with partial attendance")
        end

        it "omits the partial note when nobody has a partial attendance" do
          get roster_event_path(owned_event)

          expect(response.body).to include("1 active registrant")
          expect(response.body).not_to include("with partial attendance")
        end

        it "links each registrant row to their registration, not their profile" do
          get roster_event_path(owned_event)

          expect(response.body).to include(
            CGI.escapeHTML(edit_event_registration_path(registration, return_to: "roster"))
          )
          expect(response.body).not_to include(person_path(person))
        end

        it "excludes registrants with an inactive status" do
          cancelled = create(:person, first_name: "Grace", last_name: "Hopper")
          create(:event_registration, event: owned_event, registrant: cancelled, status: "cancelled")

          get roster_event_path(owned_event)

          expect(response.body).to include("Lovelace")
          expect(response.body).not_to include("Hopper")
        end

        it "shows a read-only attendance-status pill linking to the registration edit page" do
          registration.update!(status: "attended")

          get roster_event_path(owned_event)

          expect(response.body).to include("Attendance")
          expect(response.body).to include("Attended")
          # The pill links to the edit page (the row edits attendance there, not
          # inline) — no status <select> in the roster table.
          expect(response.body).to include(
            CGI.escapeHTML(edit_event_registration_path(registration, return_to: "roster"))
          )
          expect(response.body).not_to include("Change attendance status")
        end

        it "shows each registrant's Primary sector and Primary age group in the roster" do
          registration_form = create(:form, name: "Registration")
          create(:event_form, event: owned_event, form: registration_form, role: "registration")
          submission = create(:form_submission, person: person, form: registration_form, event: owned_event)

          sector = create(:sector, name: "Sexual Assault")
          sector_field = create(:form_field, form: registration_form, field_identifier: "primary_sector")
          create(:form_answer, form_submission: submission, form_field: sector_field, submitted_answer: sector.id.to_s)

          age_range = create(:category_type, name: "AgeRange")
          teens = create(:category, name: "Teens", category_type: age_range)
          age_field = create(:form_field, form: registration_form, field_identifier: "primary_age_group")
          create(:form_answer, form_submission: submission, form_field: age_field, submitted_answer: teens.id.to_s)

          get roster_event_path(owned_event)

          expect(response.body).to include("Primary sector")
          expect(response.body).to include("Primary age group")
          expect(response.body).to include("Sexual Assault")
          expect(response.body).to include("Teens")
        end

        it "links a registrant's organization to its profile and the CE icon to the CE registration edit" do
          ce_registration = create(:continuing_education_registration, event_registration: registration)

          get roster_event_path(owned_event)

          # Roster Org is linked to Ada via the affiliation in the registration let!.
          expect(response.body).to include(organization_path(organization))
          expect(response.body).to include(edit_continuing_education_registration_path(ce_registration))
        end

        it "shows a location column with the registrant's state abbreviation" do
          create(:address, addressable: person, state: "WY", country: nil, inactive: false)

          get roster_event_path(owned_event)

          expect(response.body).to include("Location")
          expect(response.body).to include("WY")
        end

        it "shows the ISO country code in the location column for international registrants" do
          create(:address, addressable: person, state: "ON", country: "Canada", inactive: false)

          get roster_event_path(owned_event)

          expect(response.body).to include("CAN")
        end

        it "shows a program-status column in the registrant roster" do
          get roster_event_path(owned_event)

          # "Roster Org" is the registrant's first-facilitator program → New.
          expect(response.body).to include("Program status")
          expect(response.body).to include("New")
        end

        it "labels the organizations count box and breaks it down by program status" do
          get roster_event_path(owned_event)

          expect(response.body).to include("Organizations")
          expect(response.body).to match(/\d+ new · \d+ ongoing · \d+ reinstated/)
        end

        it "links scholarship recipients to their entry on the recipients page" do
          scholarship = create(:scholarship, recipient: person)
          create(:allocation, source: scholarship, allocatable: registration)

          get roster_event_path(owned_event)

          expect(response.body).to include("fa-graduation-cap")
          expect(response.body).to include("#{recipients_event_path(owned_event)}#participant-#{registration.slug}")
        end

        it "badges a declined award on the roster instead of dropping the recipient" do
          scholarship = create(:scholarship, recipient: person)
          create(:allocation, source: scholarship, allocatable: registration)
          scholarship.reload.decline_agreement!("Timing no longer works")

          get roster_event_path(owned_event)

          expect(response.body).to include("fa-graduation-cap")
          expect(response.body).to include("Declined")
        end

        it "does not show a recipients link for registrants without a scholarship" do
          get roster_event_path(owned_event)

          expect(response.body).not_to include("#scholarship_")
        end

        # The stat bar filters this page rather than sending the admin to Manage,
        # so there's no back-link to stamp — you never leave.
        it "filters in place from the stat bar instead of leaving for Manage" do
          get roster_event_path(owned_event)

          expect(response.body).to include('id="overview"')
          expect(response.body).to include(CGI.escapeHTML(roster_event_path(owned_event, registrant_ids: registration.registrant_id.to_s)))
          expect(response.body).not_to include(%(href="#{registrants_event_path(owned_event)}?registrant_ids))
        end

        it "narrows only the table, leaving the stat bar whole, and says what's applied" do
          other = create(:person, first_name: "Zed", last_name: "Zulu")
          create(:event_registration, event: owned_event, registrant: other, status: "registered")

          get roster_event_path(owned_event, registrant_ids: registration.registrant_id.to_s)

          expect(response.body).to include("Lovelace")
          expect(response.body).not_to include("Zulu")
          expect(response.body).to include("Applied")
          expect(response.body).to include("Showing 1 of 2")
        end

        # The sector drill-in resolves ids through SectorableItem rather than an
        # EventDashboard map, so it has to stay bounded to this event's registrants —
        # someone else carrying the same sector must not leak into the table.
        it "narrows the table by a sector drill-in without pulling in non-registrants" do
          sector = create(:sector, name: "Sexual Assault")
          create(:sectorable_item, sectorable: person, sector: sector)
          outsider = create(:person, first_name: "Zed", last_name: "Zulu")
          create(:sectorable_item, sectorable: outsider, sector: sector)

          get roster_event_path(owned_event, sector: sector.id)

          expect(response.body).to include("Lovelace")
          expect(response.body).not_to include("Zulu")
          expect(response.body).to include("Showing 1 of 1")
        end

        it "returns to the roster from the registration it opened" do
          get edit_event_registration_path(registration, return_to: "roster")

          expect(response.body).to include("Roster")
          expect(response.body).to include(roster_event_path(owned_event))
        end

        it "defers the demographic charts to a lazy frame (not rendered inline)" do
          get roster_event_path(owned_event)

          expect(response.body).to include("event_roster_charts")
          expect(response.body).not_to include("All sectors")
        end

        # The Reports hub's "Breakdowns →" link arrives with ?charts=1; without this
        # it would land on a collapsed panel and show nothing.
        it "starts the breakdowns panel collapsed, and open on a ?charts=1 arrival" do
          get roster_event_path(owned_event)
          collapsed = Capybara.string(response.body)
          expect(collapsed).to have_selector("[data-panel-toggle-name='charts'].hidden", visible: :all)

          get roster_event_path(owned_event, charts: 1)
          opened = Capybara.string(response.body)
          expect(opened).not_to have_selector("div[data-panel-toggle-name='charts'].hidden", visible: :all)
          expect(opened).to have_selector("button[data-panel-toggle-name='charts'][aria-expanded='true']", visible: :all)
        end
      end

      describe "the demographic charts frame" do
        it "renders the sector breakdowns" do
          create(:sectorable_item, sectorable: person, sector: create(:sector, name: "Sexual Assault"), is_primary: true)
          create(:sectorable_item, sectorable: person, sector: create(:sector, name: "Mental Health"))

          get roster_event_path(owned_event), headers: charts_headers

          expect(response.body).to include("Primary sector")
          expect(response.body).to include("All sectors")
          expect(response.body).to include("Sexual Assault")
        end

        it "shows the free-text \"Other\" sector responses as their own detail card" do
          create(:other_response, owner: person, text: "Hospice care")

          get roster_event_path(owned_event), headers: charts_headers

          expect(response.body).to include("Other sector responses")
          expect(response.body).to include("Hospice care")
        end

        it "shows a countries breakdown from the org a registrant registered under" do
          create(:address, addressable: organization, state: "ON", country: "Canada", inactive: false)
          registration.event_registration_organizations.create!(organization: organization)

          get roster_event_path(owned_event), headers: charts_headers

          expect(response.body).to include("Canada")
          expect(response.body).to include("Countries")
        end

        it "shows a school districts breakdown from the org a registrant registered under" do
          org_address = create(:address, addressable: organization, district: "Compton Unified", inactive: false)
          person.affiliations.find_by(organization: organization).update!(organization_address: org_address, event_registration: registration)

          get roster_event_path(owned_event), headers: charts_headers

          expect(response.body).to include("School districts")
          expect(response.body).to include("Compton Unified")
        end

        it "renders the states breakdown as a US choropleth map fed by per-state counts" do
          create(:address, addressable: organization, state: "CA", inactive: false)
          registration.event_registration_organizations.create!(organization: organization)

          get roster_event_path(owned_event), headers: charts_headers

          expect(response.body).to include("States")
          expect(response.body).to include('data-controller="us-map-chart"')
          expect(response.body).to include("CA")
        end

        it "charts the organizations' program-status breakdown above the org list" do
          get roster_event_path(owned_event), headers: charts_headers

          expect(response.body).to include("Organization/program status")
          # "Roster Org" is the registrant's first-facilitator program → New.
          expect(response.body).to include("New")
        end

        it "flags scholarship-recipient orgs in the Organizations breakdown and offers a CSS filter toggle" do
          scholarship = create(:scholarship, recipient: person, amount_cents: 500)
          create(:allocation, source: scholarship, allocatable: registration, amount: 500)

          get roster_event_path(owned_event), headers: charts_headers

          # Pure-CSS toggle: a `peer` checkbox reveals the scholarship-only list.
          expect(response.body).to include("Only scholarship orgs")
          expect(response.body).to include('id="org-scholarship-filter"')
          expect(response.body).to include("peer-checked:table")
          # The recipient's org (Roster Org) is flagged with the grad-cap icon.
          expect(response.body).to include("fa-graduation-cap")
        end

        it "omits the scholarship-org filter toggle when no org has a recipient" do
          get roster_event_path(owned_event), headers: charts_headers

          expect(response.body).to include('id="all-organizations"')
          expect(response.body).not_to include("Only scholarship orgs")
        end

        it "groups registrants by the city they work in" do
          city_org = create(:organization, name: "City Org")
          create(:address, addressable: city_org, city: "Los Angeles", state: "CA", inactive: false)
          create(:affiliation, person: person, organization: city_org)
          scholarship = create(:scholarship, recipient: person, amount_cents: 500)
          create(:allocation, source: scholarship, allocatable: registration, amount: 500)

          get roster_event_path(owned_event), headers: charts_headers

          expect(response.body).to include("All cities")
          expect(response.body).to include("Los Angeles, CA")
          # Scholarship recipient in that city renders in the "(🎓 1)" parenthetical.
          expect(response.body).to include("fa-graduation-cap")
          # Same pure-CSS toggle as the Organizations card.
          expect(response.body).to include('id="city-scholarship-filter"')
        end

        it "shows a primary age group breakdown from registration responses" do
          registration_form = create(:form, name: "Registration")
          field = create(:form_field, form: registration_form, field_identifier: "primary_age_group",
                                      answer_type: :multi_select_checkbox)
          create(:event_form, event: owned_event, form: registration_form, role: "registration")
          age_range = create(:category_type, name: "AgeRange")
          adults = create(:category, name: "Adults", category_type: age_range)
          submission = create(:form_submission, person: person, form: registration_form, event: owned_event)
          create(:form_answer, form_submission: submission, form_field: field, submitted_answer: adults.id.to_s)

          get roster_event_path(owned_event), headers: charts_headers

          expect(response.body).to include("Primary age group")
          expect(response.body).to include("Adults")
          # Percentages render as always-visible text (not hover-only), so they read on mobile.
          expect(response.body).to include("100.0%")
        end

        it "shows an all age groups breakdown spanning the primary and additional questions" do
          registration_form = create(:form, name: "Registration")
          create(:event_form, event: owned_event, form: registration_form, role: "registration")
          age_range = create(:category_type, name: "AgeRange")
          adults = create(:category, name: "Adults", category_type: age_range)
          teens = create(:category, name: "Teens", category_type: age_range)
          primary_field = create(:form_field, form: registration_form, field_identifier: "primary_age_group",
                                              answer_type: :multi_select_checkbox)
          additional_field = create(:form_field, form: registration_form, field_identifier: "additional_age_groups",
                                                 answer_type: :multi_select_checkbox)
          submission = create(:form_submission, person: person, form: registration_form, event: owned_event)
          create(:form_answer, form_submission: submission, form_field: primary_field, submitted_answer: adults.id.to_s)
          create(:form_answer, form_submission: submission, form_field: additional_field, submitted_answer: teens.id.to_s)

          get roster_event_path(owned_event), headers: charts_headers

          expect(response.body).to include("All age groups")
          expect(response.body).to include("Teens")
        end

        it "shows a referral-source breakdown from the \"how did you hear\" registration answers" do
          registration_form = create(:form, name: "Registration")
          create(:event_form, event: owned_event, form: registration_form, role: "registration")
          field = create(:form_field, form: registration_form,
                                      field_identifier: FormField::REFERRAL_SOURCE_FIELD_IDENTIFIER,
                                      name: "How did you hear about this AWBW training?",
                                      answer_type: :single_select_radio)
          submission = create(:form_submission, person: person, form: registration_form, event: owned_event)
          create(:form_answer, form_submission: submission, form_field: field, submitted_answer: "Online Search")

          get roster_event_path(owned_event), headers: charts_headers

          expect(response.body).to include("How did you hear about this AWBW training?")
          expect(response.body).to include("Online Search")
        end

        it "shows a life experiences breakdown from registrants' StoryPopulation tags" do
          story_population = create(:category_type, name: "StoryPopulation")
          experience = create(:category, name: "Veterans", category_type: story_population)
          create(:categorizable_item, category: experience, categorizable: person)

          get roster_event_path(owned_event), headers: charts_headers

          expect(response.body).to include("Life experiences")
          expect(response.body).to include("Veterans")
        end

        it "hides the life experiences card when registrants have no tags" do
          get roster_event_path(owned_event), headers: charts_headers

          expect(response.body).not_to include("Life experiences")
        end

        it "anchors its breakdown sections and drills each row back into this page" do
          get roster_event_path(owned_event), headers: charts_headers

          expect(response.body).to include('id="all-organizations"')
          expect(response.body).to include('id="primary-sector"')
          # Rows filter the roster itself — nothing points at the Manage list — and
          # carry charts=1 so the panel they were clicked from is still open on arrival.
          expect(response.body).to include(CGI.escapeHTML("#{roster_event_path(owned_event)}?charts=1&registrant_ids="))
          expect(response.body).not_to include(registrants_event_path(owned_event))
        end
      end
    end
  end

  describe "GET /events/:id/staff" do
    let(:public_event) { create(:event, :published, :publicly_visible) }
    let(:staff_member) { create(:person, first_name: "Ada", last_name: "Lovelace") }

    it "renders the curated staff roster for a publicly visible event without authentication" do
      create(:event_staff, event: public_event, person: staff_member, title: "Lead facilitator")

      get staff_event_path(public_event)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Your event team")
      expect(response.body).to include("Ada")
      expect(response.body).to include("Lovelace")
      expect(response.body).to include("Lead facilitator")
    end

    it "shows only people on the staff roster, not event registrants" do
      registrant_only = create(:person, first_name: "Grace", last_name: "Hopper")
      create(:event_staff, event: public_event, person: staff_member)
      create(:event_registration, event: public_event, registrant: registrant_only, status: "registered")

      get staff_event_path(public_event)

      expect(response.body).to include("Ada")
      expect(response.body).not_to include("Grace")
    end

    it "flags a staff member who is expected to attend" do
      create(:event_staff, event: public_event, person: staff_member, expected_to_attend: true)

      get staff_event_path(public_event)

      expect(response.body).to include("Attending")
    end

    context "when the event has ended" do
      let(:ended_event) { create(:event, :published, :ended) }

      it "redirects an unauthenticated visitor" do
        get staff_event_path(ended_event)
        expect(response).to redirect_to(root_path)
      end

      it "allows an admin to view" do
        sign_in admin
        get staff_event_path(ended_event)
        expect(response).to have_http_status(:ok)
      end

      it "allows a facilitator who didn't register to view" do
        sign_in create(:user, :facilitator, :member)
        get staff_event_path(ended_event)
        expect(response).to have_http_status(:ok)
      end
    end
  end

  describe "GET /events/:id/recipients" do
    let(:event) { create(:event, start_date: 1.month.from_now, end_date: 1.month.from_now + 1.day) }
    let(:registration_form) { create(:form, name: "Registration") }
    let(:scholarship_form) { create(:form, :scholarship) }
    let(:applicant) { create(:person, first_name: "Tara", last_name: "Gallagher") }
    let(:impact_field) do
      create(:form_field, form: scholarship_form, name: "How will this help the people you serve?",
                          field_identifier: "impact_description")
    end
    let(:sector_field) do
      create(:form_field, form: registration_form, name: "Primary sector", field_identifier: "additional_sectors")
    end

    before do
      create(:event_form, :registration, event: event, form: registration_form)
      create(:event_form, :scholarship, event: event, form: scholarship_form)
      create(:event_registration, event: event, registrant: applicant, status: "registered", scholarship_requested: true)

      # Sector captured as a registration answer (resolved from the sector id).
      sector = create(:sector, name: "Sexual Assault")
      reg_submission = create(:form_submission, person: applicant, form: registration_form)
      create(:form_answer, form_submission: reg_submission, form_field: sector_field, submitted_answer: sector.id.to_s)

      # Scholarship answer rides on a separate scholarship submission.
      sch_submission = create(:form_submission, person: applicant, form: scholarship_form, role: "scholarship")
      create(:form_answer, form_submission: sch_submission, form_field: impact_field, submitted_answer: "It will let me reach more survivors.")
    end

    context "as admin" do
      before { sign_in admin }

      it "renders each applicant with their sector resolved from the form answer and scholarship answers" do
        get recipients_event_path(event)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Tara Gallagher")
        expect(response.body).to include("Sexual Assault")
        expect(response.body).to include("How will this help the people you serve?")
        expect(response.body).to include("It will let me reach more survivors.")
      end

      it "keeps a declined award on the recipient's card, struck through and badged" do
        registration = EventRegistration.find_by!(registrant: applicant, event: event)
        scholarship = create(:scholarship, recipient: applicant, amount_cents: 1000)
        create(:allocation, source: scholarship, allocatable: registration, amount: 1000)
        scholarship.reload.decline_agreement!("Timing no longer works")

        get recipients_event_path(event)

        expect(response.body).to include("Declined")
        expect(response.body).to match(/line-through[^>]*>\s*<i[^>]*sack-dollar[^>]*><\/i>\s*\$10\b/)
      end

      it "recognizes a transferred-in registrant as a scholarship recipient, marked with where they came from" do
        # Same person transfers: source award + incoming reg both belong to them.
        person = create(:person, first_name: "Transo", last_name: "Ferredin")
        original_event = create(:event, title: "Spring origin training", cost_cents: 5_000)
        source = create(:event_registration, event: original_event, registrant: person, status: "transferred_out")
        create(:allocation, source: create(:scholarship, recipient: person, amount_cents: 5_000),
               allocatable: source, amount: 5_000)
        create(:event_registration, event: event, registrant: person, status: "registered",
               transferred_from_registration: source)

        get recipients_event_path(event)

        expect(response.body).to include("Transo Ferredin")
        expect(response.body).to include("Transferred in from Spring origin training")
        expect(response.body).to include(recipients_event_path(original_event, anchor: "transferred-out"))
      end

      it "shows both the original award and one added after the transfer on the recipient's card" do
        person = create(:person, first_name: "Topped", last_name: "Up")
        source = create(:event_registration, event: create(:event, cost_cents: 5_000), registrant: person, status: "transferred_out")
        create(:allocation, source: create(:scholarship, recipient: person, amount_cents: 4_800), allocatable: source, amount: 4_800)
        incoming = create(:event_registration, event: event, registrant: person, status: "registered",
               transferred_from_registration: source)
        create(:allocation, source: create(:scholarship, recipient: person, amount_cents: 200), allocatable: incoming, amount: 200)

        get recipients_event_path(event)

        card = Nokogiri::HTML(response.body).at_css("#participant-#{incoming.slug}")
        expect(card.text).to include("$48", "$2")
      end

      it "lists a recipient who transferred out in a collapsed section, outside the recipient count" do
        person = create(:person, first_name: "Outbound", last_name: "Awardee")
        destination_event = create(:event, title: "Autumn destination training")
        source = create(:event_registration, event: event, registrant: person, status: "transferred_out")
        create(:allocation, source: create(:scholarship, recipient: person, amount_cents: 500),
               allocatable: source, amount: 500)
        create(:event_registration, event: destination_event, registrant: person, status: "registered",
               transferred_from_registration: source)

        get recipients_event_path(event)

        section = Nokogiri::HTML(response.body).at_css("details#transferred-out")
        expect(section).to be_present
        expect(section.text).to include("Outbound Awardee", "Autumn destination training")
        expect(section.at_css("a[href='#{recipients_event_path(destination_event)}']")).to be_present
        expect(EventDashboard.new(event).scholarship_recipient_count).to eq(0)
      end

      it "shows a recipient city breakdown, grouped by where they work, in the lazy charts frame" do
        org = create(:organization, name: "Reach Org")
        create(:address, addressable: org, city: "Richmond", state: "CA", inactive: false)
        create(:affiliation, person: applicant, organization: org)

        get recipients_event_path(event), headers: { "Turbo-Frame" => "recipients_charts" }

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("All cities")
        expect(response.body).to include("Richmond, CA")
      end

      # These charts cover one event, so program status has to be judged on that
      # event's start date — the same verdict its dashboard shows, and what the
      # card's note claims. The affiliation here starts after Jan 1 but before the
      # training, so the cross-event start-of-year fallback would read it as New.
      it "anchors the program-status breakdown on the event's start date" do
        org = create(:organization, name: "Anchored Org")
        create(:affiliation, organization: org, person: create(:person),
                             type: "facilitator", start_date: 2.weeks.from_now.to_date)
        registration = EventRegistration.find_by!(registrant: applicant, event: event)
        create(:event_registration_organization, event_registration: registration, organization: org)
        # Anchor the start time at noon so the event's calendar date is the same in
        # the request's viewer time zone and the assertion below, whatever the clock.
        event.update!(start_date: event.start_date.change(hour: 12))

        get recipients_event_path(event), headers: { "Turbo-Frame" => "recipients_charts" }

        card = Capybara.string(response.body).find("#organization-program-status", visible: :all)
        expect(card).to have_text(:all, "Ongoing")
        expect(card).to have_no_text(:all, "New")
        expect(card).to have_css("i[title*='#{event.start_date.strftime('%b %-d, %Y')}']", visible: :all)
      end

      it "renders the collapsible card controls and an expand/collapse-all button" do
        get recipients_event_path(event)

        expect(response.body).to include('data-controller="expandable-cards scholarship-status-toggle"')
        expect(response.body).to include("Collapse all")
        expect(response.body).to include('data-controller="expandable-card"')
        expect(response.body).to include("expandable-card#toggle")
        expect(response.body).to include('data-expandable-card-target="body"')
      end

      it "renders a page-wide toggle to show/hide scholarship status, shown by default" do
        get recipients_event_path(event)

        expect(response.body).to include('data-controller="expandable-cards scholarship-status-toggle"')
        expect(response.body).to include('data-action="scholarship-status-toggle#toggle"')
        expect(response.body).to include('data-scholarship-status-toggle-shown-value="true"')
        expect(response.body).to include("Show scholarship status")
      end

      it "renders the Recipients and Breakdowns section headers with a breakdowns toggle" do
        get recipients_event_path(event)

        expect(response.body).to include("Recipients")
        expect(response.body).to include("Breakdowns")
        expect(response.body).to include("Hide recipients")
        expect(response.body).to include("Show breakdowns")
        # The real breakdowns load lazily; no placeholder boxes remain.
        expect(response.body).not_to include("Coming soon")
      end

      # Every section toggles the same way, and its header stays put while
      # collapsed so the page still reads — the "Show …" prompt sits under it.
      it "toggles the shout outs alongside the other sections" do
        applicant.update!(shoutout_text: "This training changed how we serve survivors.")
        event.event_registrations.find_by(registrant: applicant).update!(shoutout: true)

        get recipients_event_path(event)
        page = Capybara.string(response.body)

        expect(response.body).to include("Shout outs")
        expect(response.body).to include("Hide shout outs")
        expect(page).to have_selector("[data-panel-toggle-name='shoutouts']", visible: :all)
      end

      # Same rule as the roster: a breakdown row filters the cards on this page
      # rather than navigating anywhere, and keeps the charts panel open.
      it "drills its breakdown rows back into this page" do
        get recipients_event_path(event), headers: { "Turbo-Frame" => "recipients_charts" }

        expect(response.body).to include(CGI.escapeHTML("#{recipients_event_path(event)}?charts=1&registrant_ids="))
      end

      it "narrows the cards to a drill-in, leaving the header count whole" do
        other = create(:person, first_name: "Zed", last_name: "Zulu")
        create(:event_registration, event: event, registrant: other, status: "registered", scholarship_requested: true)

        get recipients_event_path(event, registrant_ids: applicant.id.to_s)

        expect(response.body).to include("Tara Gallagher")
        expect(response.body).not_to include("Zed Zulu")
        expect(response.body).to include("Showing 1 of 2")
      end

      # The drill-in and the funder grouping are independent controls, so each has
      # to carry the other through — otherwise switching grouping silently clears
      # the applied filter and the funder buckets never narrow.
      it "keeps a drill-in applied when the funder grouping is toggled" do
        other = create(:person, first_name: "Zed", last_name: "Zulu")
        create(:event_registration, event: event, registrant: other, status: "registered", scholarship_requested: true)

        get recipients_event_path(event, registrant_ids: applicant.id.to_s)

        expect(response.body).to include(
          CGI.escapeHTML(recipients_event_path(event, registrant_ids: applicant.id.to_s, group_by: "funder"))
        )

        get recipients_event_path(event, registrant_ids: applicant.id.to_s, group_by: "funder")

        expect(response.body).to include("Tara Gallagher")
        expect(response.body).not_to include("Zed Zulu")
        # Ungrouping drops only group_by, keeping the drill-in.
        expect(response.body).to include(
          CGI.escapeHTML(recipients_event_path(event, registrant_ids: applicant.id.to_s))
        )
      end

      it "gives every section a Show/Hide control beside its heading" do
        get recipients_event_path(event)
        page = Capybara.string(response.body)

        %w[ recipients charts ].each do |panel|
          expect(page).to have_selector("button[data-panel-toggle-name='#{panel}']", visible: :all)
        end
        # The top toggle bar rides at the right of the first heading's row, so that
        # section's control is the bar's own button — whose visible label already
        # names the subject — rather than a second inline pill in the same row.
        expect(page).to have_selector("button[data-panel-toggle-name='recipients']", text: "Hide recipients", visible: :all)
        expect(page).to have_no_selector("button[data-panel-toggle-name='recipients'][aria-label^='Toggle']", visible: :all)
        # Sections further down keep the short pill; the heading beside it supplies
        # the subject, so aria-label carries it for screen readers.
        expect(page).to have_selector("button[aria-label='Toggle breakdowns']", text: "Show", visible: :all)
      end

      it "shows each recipient's awarded amount and completed tasks status" do
        event.update!(cost_cents: 50_000)
        registration = event.event_registrations.find_by(registrant: applicant)
        scholarship = create(:scholarship, recipient: applicant, amount_cents: 50_000, tasks_completed: true)
        create(:allocation, source: scholarship, allocatable: registration, amount: 50_000)

        get recipients_event_path(event)

        expect(response.body).to include('data-scholarship-status-toggle-target="status"')
        expect(response.body).to include("$500")
        expect(response.body).to include("Tasks completed")
      end

      # "recipients" already means "back to the shout-outs section" (the
      # feature-a-shout-out flow), so the name link uses its own token to come
      # back to this person's card instead.
      it "links each recipient's name to their registration, returning to their card" do
        registration = event.event_registrations.find_by(registrant: applicant)

        get recipients_event_path(event)
        expect(response.body).to include(
          CGI.escapeHTML(edit_event_registration_path(registration, return_to: "recipient_card"))
        )

        get edit_event_registration_path(registration, return_to: "recipient_card")
        expect(response.body).to include("Scholarship recipients")
        expect(response.body).to include(
          CGI.escapeHTML("#{recipients_event_path(event)}#participant-#{registration.slug}")
        )
      end

      it "links each scholarship to its edit page, returning to this recipients page" do
        event.update!(cost_cents: 50_000)
        registration = event.event_registrations.find_by(registrant: applicant)
        scholarship = create(:scholarship, recipient: applicant, amount_cents: 50_000, tasks_completed: true)
        create(:allocation, source: scholarship, allocatable: registration, amount: 50_000)

        get recipients_event_path(event)

        expect(response.body).to include(CGI.escapeHTML(edit_scholarship_path(scholarship, return_to: "recipients", participant: registration.slug)))
      end

      it "names the funder when the scholarship is drawn from a grant" do
        registration = event.event_registrations.find_by(registrant: applicant)
        org = create(:organization, name: "Joyful Heart Foundation")
        grant = create(:grant, name: "Healing Arts Fund", funder: org, amount_cents: 100_000)
        scholarship = create(:scholarship, recipient: applicant, grant: grant, amount_cents: 1_000, tasks_completed: true)
        create(:allocation, source: scholarship, allocatable: registration, amount: 1_000)

        get recipients_event_path(event)

        expect(response.body).to include("Funded by")
        expect(response.body).to include("Joyful Heart Foundation")
      end

      it "omits the funder line for a scholarship with no parent grant" do
        registration = event.event_registrations.find_by(registrant: applicant)
        scholarship = create(:scholarship, recipient: applicant, amount_cents: 1_000, tasks_completed: true)
        create(:allocation, source: scholarship, allocatable: registration, amount: 1_000)

        get recipients_event_path(event)

        expect(response.body).not_to include("Funded by")
      end

      it "flags a recipient whose tasks are still outstanding" do
        registration = event.event_registrations.find_by(registrant: applicant)
        scholarship = create(:scholarship, recipient: applicant, amount_cents: 1_000, tasks_completed: false)
        create(:allocation, source: scholarship, allocatable: registration, amount: 1_000)

        get recipients_event_path(event)

        expect(response.body).to include("$10")
        expect(response.body).to include("Tasks outstanding")
      end

      it "renders the tasks status as an inline toggle that flips the completed state" do
        registration = event.event_registrations.find_by(registrant: applicant)
        scholarship = create(:scholarship, recipient: applicant, amount_cents: 1_000, tasks_completed: false)
        create(:allocation, source: scholarship, allocatable: registration, amount: 1_000)

        get recipients_event_path(event)

        expect(response.body).to include(toggle_tasks_scholarship_path(scholarship))
        expect(response.body).to include("Mark tasks complete")
      end

      it "shows the non-facilitator affiliation's title and linked organization, excluding facilitator roles" do
        org = create(:organization, name: "Safe Harbor of Sheboygan")
        create(:affiliation, person: applicant, organization: org,
                             title: "Prevention, Education, and Outreach Specialist", start_date: 1.year.ago)
        create(:affiliation, person: applicant, organization: create(:organization, name: "Facilitator Org"),
                             type: "facilitator", start_date: 1.year.ago)

        get recipients_event_path(event)

        expect(response.body).to include("Prevention, Education, and Outreach Specialist")
        expect(response.body).to include("Safe Harbor of Sheboygan")
        expect(response.body).to include(organization_path(org))
        expect(response.body).not_to include("Facilitator Org")
      end

      it "excludes registrants who did not request a scholarship" do
        other = create(:person, first_name: "Pat", last_name: "Plain")
        create(:event_registration, event: event, registrant: other, status: "registered", scholarship_requested: false)

        get recipients_event_path(event)

        expect(response.body).not_to include("Pat Plain")
      end

      it "renders each recipient's tagged age groups as muted chips linking to the taggings filter, primary ones starred" do
        age_type = create(:category_type, name: "AgeRange", published: true)
        teens = create(:category, :published, category_type: age_type, name: "13-17")
        adults = create(:category, :published, category_type: age_type, name: "18+")
        applicant.tag_age_groups(primary_ids: [ teens.id ], additional_ids: [ adults.id ])

        get recipients_event_path(event)

        page = Capybara.string(response.body)
        expect(page).to have_content("13-17")
        expect(page).to have_content("18+")
        # Each age chip links to the taggings page filtered to that category, like
        # the sector chips do.
        expect(page).to have_css("a[href*='category_names_all=13-17']")
        expect(page).to have_css("a[href*='category_names_all=18%2B']")
        # The primary group leads with a starred, muted (neutral-grey) chip.
        expect(page).to have_css("a.text-gray-700 i.fa-star")
      end

      it "links each recipient's name row to their registration ticket" do
        registration = event.event_registrations.find_by(registrant: applicant)

        get recipients_event_path(event)

        expect(response.body).to include(registration_ticket_path(registration.slug))
      end

      it "groups recipients by funder with a linked header carrying the funder's city/state, hiding the per-card funder line" do
        registration = event.event_registrations.find_by(registrant: applicant)
        org = create(:organization, name: "Joyful Heart Foundation")
        create(:address, addressable: org, city: "Los Angeles", state: "CA")
        grant = create(:grant, name: "Healing Arts Fund", funder: org, amount_cents: 100_000)
        scholarship = create(:scholarship, recipient: applicant, grant: grant, amount_cents: 1_000)
        create(:allocation, source: scholarship, allocatable: registration, amount: 1_000)

        get recipients_event_path(event, group_by: "funder")

        expect(response).to have_http_status(:ok)
        page = Capybara.string(response.body)
        # The funder name renders as a section header linking to the funder's profile,
        # with its city/state alongside.
        expect(page).to have_css("h2 a[href='#{organization_path(org)}']", text: "Joyful Heart Foundation")
        expect(page).to have_content("Los Angeles, CA")
        expect(response.body).to include("Ungroup")
        # The redundant per-card "Funded by" line is dropped when grouped.
        expect(response.body).not_to include("Funded by")
      end

      it "shows the org linked to its website on the left and the bold recipient name linked to their profile on the right" do
        applicant.update!(shoutout_text: "Grateful to bring art to the survivors we serve.")
        event.event_registrations.find_by(registrant: applicant).update!(shoutout: true)
        org = create(:organization, name: "New Economics for Women", website_url: "https://newecon.example.org")
        create(:affiliation, person: applicant, organization: org)

        get recipients_event_path(event)

        expect(response.body).to include("Shout outs")
        expect(response.body).to include("New Economics for Women")
        expect(response.body).to include("https://newecon.example.org")
        expect(response.body).to include("Tara Gallagher")
        expect(response.body).to include(person_path(applicant))
        expect(response.body).to include("Grateful to bring art to the survivors we serve.")
      end

      it "links the org to its profile page when it has no website" do
        applicant.update!(shoutout_text: "Art is how we heal.")
        event.event_registrations.find_by(registrant: applicant).update!(shoutout: true)
        org = create(:organization, name: "Quiet Org", website_url: nil)
        create(:affiliation, person: applicant, organization: org)

        get recipients_event_path(event)

        expect(response.body).to include(organization_path(org))
      end

      it "shows the recipient's primary sector and age group in parentheses after their name" do
        age_range = create(:category_type, name: "AgeRange")
        applicant.sectorable_items.create!(sector: create(:sector, name: "Domestic Violence"), is_primary: true)
        create(:categorizable_item, category: create(:category, name: "Teens", category_type: age_range), categorizable: applicant)
        applicant.update!(shoutout_text: "Here to help.")
        event.event_registrations.find_by(registrant: applicant).update!(shoutout: true)

        get recipients_event_path(event)

        expect(response.body).to include("(Domestic Violence, Teens)")
      end

      it "omits the shout-out block for registrants who did not opt in" do
        applicant.update!(shoutout_text: "I have text but did not opt in.")

        get recipients_event_path(event)

        expect(response.body).not_to include("Shout outs")
      end

      it "offers a recipient search that posts to feature a chosen recipient" do
        applicant.update!(shoutout_text: "Grateful to serve.")
        registration = event.event_registrations.find_by(registrant: applicant)
        registration.update!(shoutout: true)

        get recipients_event_path(event)

        expect(response.body).to include("Add shoutout")
        expect(response.body).to include(feature_recipient_shoutout_event_path(event))
        # The recipient is an option, valued by their registration id.
        expect(response.body).to include("value=\"#{registration.id}\"")
      end

      it "links each shout-out row to that registrant's registration edit form" do
        applicant.update!(shoutout_text: "Grateful to serve.")
        registration = event.event_registrations.find_by(registrant: applicant)
        registration.update!(shoutout: true)

        get recipients_event_path(event)

        expect(response.body).to include(edit_event_registration_path(registration.id, return_to: "recipients", anchor: "shout-out"))
      end

      describe "POST /events/:id/feature_recipient_shoutout" do
        it "flags the registration and sends the admin to its edit form" do
          registration = event.event_registrations.find_by(registrant: applicant)

          post feature_recipient_shoutout_event_path(event), params: { registration_id: registration.id }

          expect(registration.reload.shoutout).to be(true)
          expect(response).to have_http_status(:see_other)
          expect(response).to redirect_to(
            edit_event_registration_path(registration, return_to: "recipients")
          )
        end

        it "seeds the shout-out text from the profile bio when it is blank" do
          applicant.update!(bio: "Two decades bringing art to survivors.", profile_show_bio: true, shoutout_text: nil)
          registration = event.event_registrations.find_by(registrant: applicant)

          post feature_recipient_shoutout_event_path(event), params: { registration_id: registration.id }

          expect(applicant.reload.shoutout_text).to eq("Two decades bringing art to survivors.")
        end

        it "does not overwrite existing shout-out text with the bio" do
          applicant.update!(bio: "Bio text.", shoutout_text: "Custom shout-out.")
          registration = event.event_registrations.find_by(registrant: applicant)

          post feature_recipient_shoutout_event_path(event), params: { registration_id: registration.id }

          expect(applicant.reload.shoutout_text).to eq("Custom shout-out.")
        end

        it "leaves the shout-out text blank when the profile bio is hidden" do
          applicant.update!(bio: "Hidden bio.", profile_show_bio: false, shoutout_text: nil)
          registration = event.event_registrations.find_by(registrant: applicant)

          post feature_recipient_shoutout_event_path(event), params: { registration_id: registration.id }

          expect(applicant.reload.shoutout_text).to be_blank
        end

        it "returns to the recipients page with an alert when no recipient is chosen" do
          post feature_recipient_shoutout_event_path(event), params: { registration_id: "" }

          expect(response).to have_http_status(:see_other)
          expect(response).to redirect_to(recipients_event_path(event))
        end

        it "warns and does not feature a transferred-out registration (#1944)" do
          registration = event.event_registrations.find_by(registrant: applicant)
          registration.update!(status: "transferred_out")

          post feature_recipient_shoutout_event_path(event), params: { registration_id: registration.id }

          expect(registration.reload.shoutout).to be(false)
          expect(response).to have_http_status(:see_other)
          expect(response).to redirect_to(recipients_event_path(event))
          expect(flash[:alert]).to match(/transferred out|locked/i)
        end
      end
    end

    context "as non-admin non-owner" do
      before { sign_in user }

      it "redirects" do
        get recipients_event_path(event)
        expect(response).to redirect_to(root_path)
      end
    end
  end

  describe "Google Analytics snippets" do
    context "as admin" do
      before { sign_in admin }

      it "saves snippet fields on update" do
        patch event_path(event), params: { event: {
          ga4_snippet: "<script>console.log('GA4')</script>",
          gtm_head_snippet: "<script>console.log('GTM Head')</script>",
          gtm_body_snippet: "<script>console.log('GTM Body')</script>"
        } }
        event.reload
        expect(event.ga4_snippet).to eq("<script>console.log('GA4')</script>")
        expect(event.gtm_head_snippet).to eq("<script>console.log('GTM Head')</script>")
        expect(event.gtm_body_snippet).to eq("<script>console.log('GTM Body')</script>")
      end

      it "renders snippets on show page" do
        event.update!(
          ga4_snippet: "<script>console.log('GA4')</script>",
          gtm_head_snippet: "<script>console.log('GTM Head')</script>",
          gtm_body_snippet: "<script>console.log('GTM Body')</script>"
        )
        get event_path(event)
        expect(response.body).to include("console.log('GA4')")
        expect(response.body).to include("console.log('GTM Head')")
        expect(response.body).to include("console.log('GTM Body')")
      end

      it "does not render snippets when not set" do
        get event_path(event)
        expect(response.body).not_to include("ga4_snippet")
        expect(response.body).not_to include("gtm_head_snippet")
        expect(response.body).not_to include("gtm_body_snippet")
      end
    end

    context "as non-admin owner" do
      let(:owned_event) { create(:event, created_by: user) }

      before { sign_in user }

      it "ignores snippet params on update" do
        patch event_path(owned_event), params: { event: {
          ga4_snippet: "<script>alert('xss')</script>",
          gtm_head_snippet: "<script>alert('xss')</script>",
          gtm_body_snippet: "<script>alert('xss')</script>"
        } }
        owned_event.reload
        expect(owned_event.ga4_snippet).to be_nil
        expect(owned_event.gtm_head_snippet).to be_nil
        expect(owned_event.gtm_body_snippet).to be_nil
      end
    end
  end

  describe "event staff" do
    let(:published_event) { create(:event, :published) }
    let(:staffer) { create(:person, first_name: "Dana", last_name: "Reed") }

    describe "GET /staff" do
      it "shows connected staff with their title in bold" do
        create(:event_staff, event: published_event, person: staffer, title: "Lead facilitator")
        sign_in admin
        get staff_event_path(published_event)
        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Dana Reed")
        expect(response.body).to include("Lead facilitator")
      end

      it "links admins to the edit staff page" do
        sign_in admin
        get staff_event_path(published_event)
        expect(response.body).to include(edit_staff_event_path(published_event))
      end

      it "shows a staff member's license credentials when their profile allows it" do
        staffer.update!(profile_show_credentials: true)
        create(:professional_license, person: staffer, kind: "LMFT", number: "44556")
        create(:event_staff, event: published_event, person: staffer)
        sign_in admin
        get staff_event_path(published_event)
        expect(response.body).to include("LMFT")
      end

      it "hides a staff member's license credentials when their profile disallows it" do
        staffer.update!(profile_show_credentials: false)
        create(:professional_license, person: staffer, kind: "LMFT", number: "44556")
        create(:event_staff, event: published_event, person: staffer)
        sign_in admin
        get staff_event_path(published_event)
        expect(response.body).not_to include("LMFT")
      end

      it "joins a staff member's multiple license credentials comma-separated" do
        staffer.update!(profile_show_credentials: true)
        create(:professional_license, person: staffer, kind: "LMFT", number: "44556")
        create(:professional_license, person: staffer, kind: "LCSW", number: "77889")
        create(:event_staff, event: published_event, person: staffer)
        credentials = staffer.reload.license_credentials
        expect(credentials).to include(", ").and(include("LMFT")).and(include("LCSW"))
        sign_in admin
        get staff_event_path(published_event)
        expect(response.body).to include(credentials)
      end
    end

    describe "GET /staff/edit" do
      it "renders for an admin" do
        sign_in admin
        get edit_staff_event_path(published_event)
        expect(response).to have_http_status(:ok)
      end

      it "renders the bio control and the person's profile bio for an existing staff member" do
        staffer.update!(bio: "A seasoned facilitator", profile_show_bio: true)
        create(:event_staff, event: published_event, person: staffer)
        sign_in admin
        get edit_staff_event_path(published_event)
        expect(response.body).to include("event-staff-bio")
        expect(response.body).to include("Profile bio")
        expect(response.body).to include("A seasoned facilitator")
      end

      it "redirects a non-admin" do
        sign_in user
        get edit_staff_event_path(published_event)
        expect(response).to redirect_to(root_path)
      end
    end

    describe "PATCH /staff" do
      it "rejects adding the same person to the staff twice in one submission" do
        sign_in admin
        expect {
          patch staff_event_path(published_event), params: {
            event: {
              event_staffs_attributes: {
                "0" => { person_id: staffer.id, title: "Lead facilitator" },
                "1" => { person_id: staffer.id, title: "Assistant" }
              }
            }
          }
        }.not_to change(EventStaff, :count)
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "adds a staff member to the event" do
        sign_in admin
        expect {
          patch staff_event_path(published_event), params: {
            event: {
              event_staffs_attributes: {
                "0" => { person_id: staffer.id, title: "Staff", expected_to_attend: "1" }
              }
            }
          }
        }.to change(EventStaff, :count).by(1)
        staff = published_event.event_staffs.last
        expect(staff.person).to eq(staffer)
        expect(staff.title).to eq("Staff")
        expect(staff.expected_to_attend).to be(true)
        expect(response).to redirect_to(staff_event_path(published_event))
      end

      it "returns to the sample staff callout preview when opened from there" do
        sign_in admin
        patch staff_event_path(published_event, return_to: "sample_staff"), params: {
          event: { event_staffs_attributes: { "0" => { person_id: staffer.id, title: "Staff" } } }
        }
        expect(response).to redirect_to(sample_staff_event_path(published_event))
      end

      it "returns to the registrant's staff callout page when opened from there" do
        registration = create(:event_registration, event: published_event)
        sign_in admin
        patch staff_event_path(published_event, return_to: "registration_staff", reg: registration.slug), params: {
          event: { event_staffs_attributes: { "0" => { person_id: staffer.id, title: "Staff" } } }
        }
        expect(response).to redirect_to(registration_staff_path(registration.slug))
      end

      it "saves an optional event-specific bio that overrides the profile bio" do
        sign_in admin
        patch staff_event_path(published_event), params: {
          event: {
            event_staffs_attributes: {
              "0" => { person_id: staffer.id, title: "Staff", bio: "Custom event bio" }
            }
          }
        }
        expect(published_event.event_staffs.last.bio).to eq("Custom event bio")
      end

      it "clears the event bio when submitted blank, falling back to the profile bio" do
        staffer.update!(bio: "Profile bio", profile_show_bio: true)
        event_staff = create(:event_staff, event: published_event, person: staffer, bio: "Old event bio")
        sign_in admin
        patch staff_event_path(published_event), params: {
          event: {
            event_staffs_attributes: {
              "0" => { id: event_staff.id, person_id: staffer.id, bio: "" }
            }
          }
        }
        expect(event_staff.reload.bio).to be_nil
        get staff_event_path(published_event)
        expect(response.body).to include("Profile bio")
      end

      it "removes a staff member when _destroy is set" do
        event_staff = create(:event_staff, event: published_event, person: staffer)
        sign_in admin
        expect {
          patch staff_event_path(published_event), params: {
            event: {
              event_staffs_attributes: {
                "0" => { id: event_staff.id, _destroy: "1" }
              }
            }
          }
        }.to change(EventStaff, :count).by(-1)
      end

      it "forbids a non-admin" do
        sign_in user
        patch staff_event_path(published_event), params: {
          event: { event_staffs_attributes: { "0" => { person_id: staffer.id, title: "Staff" } } }
        }
        expect(response).to redirect_to(root_path)
      end
    end
  end

  describe "GET /show register button for signed-in users" do
    let(:registerable_event) { create(:event, :published) }
    let(:one_click_action) { "/events/#{registerable_event.id}/registrations" }
    let(:form_path) { new_event_public_registration_path(registerable_event) }

    before { sign_in user }

    it "renders a one-click register button when no registration form is linked" do
      get event_url(registerable_event)
      expect(response.body).to include(one_click_action)
      expect(response.body).not_to include(form_path)
    end

    it "routes to the registration form when one is linked" do
      form = create(:form, name: "Registration")
      create(:event_form, event: registerable_event, form: form, role: "registration")
      get event_url(registerable_event)
      expect(response.body).to include(form_path)
    end

    it "renders a one-click button when a form is linked but signed_in_one_click is enabled" do
      form = create(:form, name: "Registration")
      create(:event_form, event: registerable_event, form: form, role: "registration")
      registerable_event.update!(signed_in_one_click_enabled: true)
      get event_url(registerable_event)
      expect(response.body).to include(one_click_action)
      expect(response.body).not_to include(form_path)
    end
  end

  describe "POST /send_reminder" do
    let!(:registration_one) { create(:event_registration, event: event) }
    let!(:registration_two) { create(:event_registration, event: event) }

    before { sign_in admin }

    it "creates one reminder notification per selected registrant" do
      expect {
        post send_reminder_event_path(event), params: {
          registration_ids: [ registration_one.id, registration_two.id ],
          custom_message: "See you soon!"
        }
      }.to change { Notification.where(kind: "event_registration_reminder").count }.by(2)

      expect(response).to redirect_to(registrants_event_path(event))
    end

    it "sends a single admin FYI summarizing the batch" do
      expect {
        post send_reminder_event_path(event), params: {
          registration_ids: [ registration_one.id, registration_two.id ],
          custom_message: "See you soon!"
        }
      }.to have_enqueued_mail(EventMailer, :event_registration_reminder_fyi).once
    end

    it "stores the custom message and recipient on each notification" do
      post send_reminder_event_path(event), params: {
        registration_ids: [ registration_one.id ],
        custom_message: "See you soon!"
      }

      notification = Notification.find_by(kind: "event_registration_reminder", noticeable: registration_one)
      expect(notification.custom_message).to eq("See you soon!")
      expect(notification.recipient_role).to eq("person")
      expect(notification.recipient_email).to eq(registration_one.registrant.preferred_email)
    end

    it "stores the custom subject on each notification" do
      post send_reminder_event_path(event), params: {
        registration_ids: [ registration_one.id ],
        custom_subject: "Don't miss our event!"
      }

      notification = Notification.find_by(kind: "event_registration_reminder", noticeable: registration_one)
      expect(notification.custom_subject).to eq("Don't miss our event!")
    end

    it "creates no notifications when nothing is selected" do
      expect {
        post send_reminder_event_path(event), params: { registration_ids: [] }
      }.not_to change(Notification, :count)

      expect(response).to redirect_to(preview_reminder_event_path(event, custom_message: "", custom_subject: "", hide_event_card: "0", hide_ticket_button: "0", hide_ce_deadlines: "0"))
    end

    it "logs an Ahoy event with the recipient count on a successful send" do
      expect(Analytics::AhoyTracker).to receive(:track_event)
        .with(anything, "view.events.send_reminder", { event_id: event.id, recipient_count: 2 })
      post send_reminder_event_path(event), params: { registration_ids: [ registration_one.id, registration_two.id ] }
    end

    it "logs nothing when nothing is selected" do
      expect(Analytics::AhoyTracker).not_to receive(:track_event)
      post send_reminder_event_path(event), params: { registration_ids: [] }
    end
  end

  describe "POST /confirm_reminder" do
    let!(:registration) { create(:event_registration, event: event) }

    before { sign_in admin }

    it "logs an Ahoy page-view event when it renders the confirmation" do
      expect(Analytics::AhoyTracker).to receive(:track_event).with(anything, "view.events.confirm_reminder", { event_id: event.id })
      post confirm_reminder_event_path(event), params: { registration_ids: [ registration.id ] }
    end

    it "logs nothing when it bounces back for having no recipients" do
      expect(Analytics::AhoyTracker).not_to receive(:track_event)
      post confirm_reminder_event_path(event), params: { registration_ids: [] }
    end
  end

  describe "GET /registrants" do
    let!(:registration) { create(:event_registration, event: event) }

    before { sign_in admin }

    it "does not show the registrant's affiliation organization names (moved to the link-organization page)" do
      create(:affiliation, person: registration.registrant,
        organization: create(:organization, name: "Helping Hands Center"),
        type: "facilitator")

      get registrants_event_path(event)

      expect(response.body).not_to include("Helping Hands Center")
    end
  end
end
