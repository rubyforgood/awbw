require "rails_helper"

RSpec.describe "Event registration edit page", type: :system do
  let(:admin) { create(:user, :with_person, super_user: true) }
  let(:event) { create(:event, :published, title: "Test Event") }
  let!(:registration) { create(:event_registration, event: event, registrant: admin.person) }

  describe "a locked registration" do
    it "keeps the dimmed cards spaced apart like an unlocked form" do
      driven_by(:selenium_chrome_headless)
      locked = create(:event_registration, event: event, status: "transferred_out")

      sign_in(admin)
      visit edit_event_registration_path(locked)
      expect(page).to have_css("fieldset[disabled]", count: 5)

      gaps = page.evaluate_script(<<~JS)
        (() => {
          const stack = document.querySelector('[data-controller="org-toggle"]');
          const cards = [ ...stack.children ].flatMap(el => {
            const fieldset = el.querySelector(":scope > fieldset");
            return fieldset ? [ ...fieldset.children ] : [ el ];
          });
          return cards.slice(1).map((card, i) =>
            Math.round(card.getBoundingClientRect().top - cards[i].getBoundingClientRect().bottom));
        })()
      JS

      expect(gaps).to all(eq(24))
    end

    it "marks each dimmed section with a lock that explains why on hover" do
      locked = create(:event_registration, event: event, status: "transferred_out")

      sign_in(admin)
      visit edit_event_registration_path(locked)

      expect(page).to have_css("fieldset[disabled] + [title='#{EventRegistrationsHelper::LOCKED_SECTION_NOTE}'] .fa-lock", count: 5)
    end

    it "shows no locks on an unlocked registration" do
      sign_in(admin)
      visit edit_event_registration_path(registration)

      expect(page).to have_no_css("[title='#{EventRegistrationsHelper::LOCKED_SECTION_NOTE}']")
    end
  end

  describe "user account square" do
    it "links to the registrant's user account" do
      sign_in(admin)
      visit edit_event_registration_path(registration)

      expect(page).to have_link("User account", href: user_path(admin))
    end

    it "offers to create a user when the registrant has none" do
      registration_without_user = create(:event_registration, event: event,
        registrant: create(:person, :without_user, email: "new-account@example.com"))

      sign_in(admin)
      visit edit_event_registration_path(registration_without_user)

      expect(page).to have_link("Create user",
        href: event_registration_account_path(registration_without_user))
    end

    it "creates the account with basic access from that link" do
      registrant = create(:person, :without_user, email: "new-account@example.com")
      registration_without_user = create(:event_registration, event: event, registrant: registrant)

      sign_in(admin)
      visit edit_event_registration_path(registration_without_user)
      click_link "Create user"

      expect(page).to have_content("Portal access granted")
      expect(registrant.reload.user).to be_basic_access
    end
  end

  describe "Linked organizations card" do
    let(:organization) { create(:organization, name: "Asian Women Shelter") }

    it "renders a linked organization as a profile link with a × removal toggle" do
      create(:event_registration_organization, event_registration: registration, organization: organization)

      sign_in(admin)
      visit edit_event_registration_path(registration)

      within("section", text: "Linked organizations") do
        expect(page).to have_link("Asian Women Shelter", href: organization_path(organization))
        # The × is a <label for> wired to the (visually hidden) checkbox that
        # submits the link — unchecking it marks the org for removal on save.
        expect(page).to have_css("label[for='org_chip_#{organization.id}']")
        expect(page).to have_field("event_registration[organization_ids][]", type: "checkbox", with: organization.id.to_s, visible: :all)
      end
    end
  end

  describe "payment & allocation history" do
    it "shows the cost/allocated/due totals with nothing allocated" do
      sign_in(admin)
      visit edit_event_registration_path(registration)

      within("section", text: "Registration payments and allocations") do
        expect(page).to have_text(/registration cost/i)
        expect(page).to have_text(/amount allocated/i)
        expect(page).to have_text(/amount due/i)
        expect(page).to have_text("$10.99")
        expect(page).to have_text("$0")
      end
    end

    it "sums allocations into the amount allocated total (no line items)" do
      payment = create(:payment, amount_cents: 1000, amount_cents_remaining: 1000)
      create(:allocation, source: payment, allocatable: registration, amount: 1000)

      sign_in(admin)
      visit edit_event_registration_path(registration)

      within("section", text: "Registration payments and allocations") do
        expect(page).to have_text(/amount allocated/i)
        expect(page).to have_text("$10")
        expect(page).to have_no_text("Source")
      end
    end

    it "shows a fully-allocated state when the cost is fully allocated" do
      payment = create(:payment, amount_cents: 1099, amount_cents_remaining: 1099)
      create(:allocation, source: payment, allocatable: registration, amount: 1099)

      sign_in(admin)
      visit edit_event_registration_path(registration)

      within("section", text: "Registration payments and allocations") do
        expect(page).to have_text("Nothing")
      end
    end
  end

  describe "scholarship box" do
    it "offers an Add scholarship link and does not create one from the checkbox alone" do
      sign_in(admin)
      visit edit_event_registration_path(registration)

      within("section", text: "Scholarship") do
        expect(page).to have_link("Add scholarship")
        check "Requested", allow_label_click: true
        expect(page).to have_link("Add scholarship")
      end

      expect(registration.scholarships.count).to eq(0)
    end

    it "keeps the Edit jump link and shows the tasks-completed chip in the scholarship theme color at the bottom" do
      scholarship = create(:scholarship, recipient: registration.registrant, amount_cents: 1_000, tasks_completed: true)
      create(:allocation, source: scholarship, allocatable: registration, amount: 1_000)

      sign_in(admin)
      visit edit_event_registration_path(registration)

      within("section", text: "Scholarship") do
        expect(page).to have_link("Edit", href: edit_scholarship_path(scholarship, return_to: "registration"))
        # Tasks-completed chip uses the scholarships theme (fuchsia), not green.
        expect(page).to have_css("span.bg-fuchsia-50.text-fuchsia-700", text: "Tasks completed")
        expect(page).to have_no_css("span.bg-green-50.text-green-700", text: "Tasks completed")
      end
    end

    it "shows an orange tasks-outstanding chip when the scholarship's tasks are incomplete" do
      scholarship = create(:scholarship, recipient: registration.registrant, amount_cents: 1_000, tasks_completed: false)
      create(:allocation, source: scholarship, allocatable: registration, amount: 1_000)

      sign_in(admin)
      visit edit_event_registration_path(registration)

      within("section", text: "Scholarship") do
        expect(page).to have_css("span.bg-amber-50.text-amber-700", text: "Tasks outstanding")
        expect(page).to have_no_css("span", text: "Tasks completed")
      end
    end

    it "links the grant's organization funder to its profile" do
      organization = create(:organization, name: "Acme Foundation")
      grant = create(:grant, funder: organization)
      scholarship = create(:scholarship, recipient: registration.registrant, amount_cents: 1_000, grant: grant)
      create(:allocation, source: scholarship, allocatable: registration, amount: 1_000)

      sign_in(admin)
      visit edit_event_registration_path(registration)

      within("section", text: "Scholarship") do
        expect(page).to have_text("Funder:")
        expect(page).to have_link("Acme Foundation", href: organization_path(organization))
      end
    end

    it "links the grant's person funder to its profile" do
      funder = create(:person, first_name: "Dana", last_name: "Funder")
      grant = create(:grant, :donated_by_person, funder: funder)
      scholarship = create(:scholarship, recipient: registration.registrant, amount_cents: 1_000, grant: grant)
      create(:allocation, source: scholarship, allocatable: registration, amount: 1_000)

      sign_in(admin)
      visit edit_event_registration_path(registration)

      within("section", text: "Scholarship") do
        expect(page).to have_link(funder.full_name, href: person_path(funder))
      end
    end

    it "shows no funder text (just a spacer) when the scholarship has no grant" do
      scholarship = create(:scholarship, recipient: registration.registrant, amount_cents: 1_000)
      create(:allocation, source: scholarship, allocatable: registration, amount: 1_000)

      sign_in(admin)
      visit edit_event_registration_path(registration)

      within("section", text: "Scholarship") do
        expect(page).to have_no_text("Funder:")
      end
    end
  end

  describe "shout out box" do
    it "stores the shout-out text on the registrant and flags the registration when saved" do
      sign_in(admin)
      visit edit_event_registration_path(registration)

      within("section", text: "Shout out") do
        fill_in "Shout-out text", with: "Grateful to bring art to the survivors we serve."
        check "Feature on the recipients page", allow_label_click: true
      end

      click_on "Save"

      expect(page).to have_current_path(registrants_event_path(event, highlight: registration.id))
      expect(registration.reload.shoutout).to be(true)
      expect(registration.registrant.reload.shoutout_text).to eq("Grateful to bring art to the survivors we serve.")
    end
  end

  describe "registration status box" do
    it "flags the status as unsaved when changed until the form is saved" do
      sign_in(admin)
      visit edit_event_registration_path(registration)

      badge = "[data-attendance-status-target='dirty']"
      expect(page).to have_no_css(badge, visible: true)

      find("select[name='event_registration[status]']")
        .find(:option, "No show").select_option

      expect(page).to have_css(badge, visible: true, text: "Unsaved")
    end
  end

  describe "per-day attendance checkboxes" do
    it "renders a checkbox per event day, reflecting stored state, and persists changes" do
      registration.update!(completed_day_1: true)

      sign_in(admin)
      visit edit_event_registration_path(registration)

      # The event spans 3 days, so Days 1-3 show (and no Day 4).
      expect(page).to have_field("Day 1", checked: true)
      expect(page).to have_field("Day 2", checked: false)
      expect(page).to have_field("Day 3", checked: false)
      expect(page).to have_no_field("Day 4")

      check "Day 2", allow_label_click: true
      click_on "Save"

      expect(page).to have_current_path(registrants_event_path(event, highlight: registration.id))
      expect(registration.reload.completed_day_1).to be(true)
      expect(registration.completed_day_2).to be(true)
    end

    it "derives the attendance status from the checked days and saves both together" do
      sign_in(admin)
      visit edit_event_registration_path(registration)

      badge = "[data-attendance-status-target='dirty']"
      expect(page).to have_no_css(badge, visible: true)

      # Checking every day rolls the status forward to Attended (mirrors onboarding).
      check "Day 1", allow_label_click: true
      check "Day 2", allow_label_click: true
      check "Day 3", allow_label_click: true

      expect(page).to have_css(badge, visible: true, text: "Unsaved")
      expect(page).to have_select("event_registration[status]", selected: "Attended")

      click_on "Save"

      # Wait for the save round-trip to land before reading the database.
      expect(page).to have_current_path(registrants_event_path(event, highlight: registration.id))
      expect(registration.reload.status).to eq("attended")
      expect(registration.completed_day_count).to eq(3)
    end

    it "leaves an inactive status untouched when days are toggled" do
      registration.update!(status: "cancelled")

      sign_in(admin)
      visit edit_event_registration_path(registration)

      check "Day 1", allow_label_click: true

      # Cancelled is a deliberate manual state, so toggling a day never overrides it.
      expect(page).to have_select("event_registration[status]", selected: "Cancelled")
    end
  end

  describe "communications in the combined section" do
    it "lists communications filed against this registration" do
      create(:notification,
             noticeable: registration,
             recipient_email: registration.registrant.preferred_email,
             email_subject: "Event registration confirmed")

      sign_in(admin)
      visit edit_event_registration_path(registration)

      notification = Notification.find_by!(email_subject: "Event registration confirmed")

      within("#comments-section") do
        expect(page).to have_text("Event registration confirmed")
        # The whole row links through to the communication's detail page.
        expect(page).to have_link("Event registration confirmed", href: notification_path(notification))
        expect(page).to have_link("View all", href: /comments_and_communications/)
      end
    end

    describe "on a narrow screen" do
      before do
        @window_size = page.current_window.size
        page.current_window.resize_to(566, 900)
      end

      # The browser outlives this spec, so hand the next one back the window it had.
      after { page.current_window.resize_to(*@window_size) }

      it "keeps the header controls and row subjects in view" do
        create(:notification,
               noticeable: registration,
               recipient_email: registration.registrant.preferred_email,
               email_subject: "Event registration confirmed")
        create(:comment, commentable: registration, topic: "Parking", body: "Asked about the lot")

        sign_in(admin)
        visit edit_event_registration_path(registration)

        within("#comments-section") do
          expect(page).to have_text("Event registration confirmed")
          expect(page).to have_text("Asked about the lot")
        end

        clipped = page.evaluate_script(<<~JS)
          (() => {
            const section = document.querySelector("#comments-section");
            const right = section.getBoundingClientRect().right;
            return [ ...section.querySelectorAll(":scope > div:first-child *") ]
              .filter(el => el.getBoundingClientRect().right > right)
              .map(el => el.textContent.trim());
          })()
        JS

        expect(clipped).to be_empty
      end
    end

    it "logs a notification inline, saved with the form" do
      sign_in(admin)
      visit edit_event_registration_path(registration)

      within("#comments-section") do
        click_on "Add communication"
        # Wait for cocoon to insert the field and the paginated-fields controller
        # to finish its re-render before typing, so the input node isn't swapped
        # mid-fill (which raced as a stale-node error).
        expect(page).to have_field("Subject")
        fill_in "Subject", with: "Called about parking"
      end

      # Confirm the inline field registered its value before submitting, then wait
      # for the save round-trip to finish before checking the database.
      expect(page).to have_field("Subject", with: "Called about parking")
      click_on "Save"
      expect(page).to have_text("successfully updated")

      notification = registration.notifications.find_by(email_subject: "Called about parking")
      expect(notification).to be_present
      expect(notification.channel).to eq("email")
    end
  end

  describe "comments box" do
    it "keeps a newly added comment visible even past the first page" do
      create_list(:comment, 5, commentable: registration)

      sign_in(admin)
      visit edit_event_registration_path(registration)

      within("#comments-section") do
        click_on "Add comment"
      end

      expect(page).to have_field("Type your comment")
    end
  end

  describe "Organizations / scholarship / CE row visibility" do
    it "shows scholarship (paid) and hides CE (no hours), widening organizations to two columns" do
      sign_in(admin)
      visit edit_event_registration_path(registration)

      expect(page).to have_css("h2", text: "Scholarship")
      expect(page).to have_no_css("h2", text: "Continuing education")
      expect(page).to have_css("section.sm\\:col-span-2", text: "organizations")
    end

    it "shows scholarship and CE for a paid, CE-eligible event with organizations at one column" do
      event.update!(ce_hours_offered: 6)
      sign_in(admin)
      visit edit_event_registration_path(registration)

      expect(page).to have_css("h2", text: "Scholarship")
      expect(page).to have_css("h2", text: "Continuing education")
      expect(page).to have_css("section.sm\\:col-span-1", text: "organizations")
    end

    it "hides the scholarship box for a free event" do
      event.update!(cost_cents: 0, ce_hours_offered: 6)
      sign_in(admin)
      visit edit_event_registration_path(registration)

      expect(page).to have_no_css("h2", text: "Scholarship")
      expect(page).to have_css("h2", text: "Continuing education")
      expect(page).to have_css("section.sm\\:col-span-2", text: "organizations")
    end

    it "still shows the scholarship box when a scholarship was awarded before the event became free" do
      scholarship = create(:scholarship, recipient: registration.registrant, amount_cents: 1_000)
      create(:allocation, source: scholarship, allocatable: registration, amount: 1_000)
      event.update!(cost_cents: 0)

      sign_in(admin)
      visit edit_event_registration_path(registration)

      expect(page).to have_css("h2", text: "Scholarship")
    end

    it "fills the full row with organizations for a free event with no CE hours" do
      event.update!(cost_cents: 0)
      sign_in(admin)
      visit edit_event_registration_path(registration)

      expect(page).to have_no_css("h2", text: "Scholarship")
      expect(page).to have_no_css("h2", text: "Continuing education")
      expect(page).to have_css("section.sm\\:col-span-3", text: "organizations")
    end
  end

  describe "delete button" do
    it "deletes the registration" do
      sign_in(admin)
      visit edit_event_registration_path(registration)

      accept_confirm("Are you sure you want to delete?") do
        click_on "Delete"
      end

      expect(page).to have_current_path(event_registrations_path)
      expect(page).to have_text("Registration deleted")
      expect(EventRegistration.exists?(registration.id)).to be false
    end
  end
end
