require "rails_helper"

RSpec.describe "Comments and communications", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:person) { create(:person, email: "primary@example.com") }

  describe "GET /comments_and_communications?person_id=" do
    before { sign_in admin }

    it "renders the page shell with the filter bar" do
      get comments_and_communications_path(person_id: person.id)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Comments &amp; communications")
      # The shared filters, each answered on both models' own columns.
      expect(response.body).to include("Subject or topic")
      expect(response.body).to include("From or author")
      expect(response.body).to include("Attached to")
      expect(response.body).to include("Follow-up")
    end

    # The filter bar is a GET form, so the browser replaces the action's query string
    # with the form's own fields — the scope has to be a field to survive a filter.
    it "carries the person scope through the filter form" do
      get comments_and_communications_path(person_id: person.id)

      form = Nokogiri::HTML(response.body).at_css("form##{CommentsHelper::FEED_FILTER_FORM_ID}")
      scope = form.at_css("input[type='hidden'][name='person_id']")
      expect(scope&.[]("value")).to eq(person.id.to_s)
    end

    it "leaves the scope field out of the everyone feed" do
      get comments_and_communications_path

      form = Nokogiri::HTML(response.body).at_css("form##{CommentsHelper::FEED_FILTER_FORM_ID}")
      expect(form.at_css("input[type='hidden'][name='person_id']")).to be_nil
    end

    it "titles the page with the person's edit chip, showing their name and email" do
      get comments_and_communications_path(person_id: person.id)

      edit_path = edit_person_path(person, return_to: "comments_and_communications", feed_person_id: person.id)
      chip = Nokogiri::HTML(response.body).at_css("h1 a[href='#{edit_path}']")
      expect(chip.text).to include(person.full_name)
      expect(chip.text).to include("primary@example.com")
    end

    it "shows affiliated-since and current facilitator terms on hover over the person chip" do
      organization = create(:organization, name: "Riverside Shelter")
      create(:affiliation, person: person, title: "Board member", start_date: Date.new(2021, 5, 1))
      create(:affiliation, :facilitator, person: person, organization: organization, start_date: Date.new(2023, 3, 1), end_date: 2.years.from_now)

      get comments_and_communications_path(person_id: person.id)

      card = Nokogiri::HTML(response.body).at_css("h1 .group\\/person")
      expect(card.text).to include("Affiliated since May 2021")
      expect(card.text).to include("Riverside Shelter")
      expect(card.text).to include("Active")
      expect(card.text).to include("Started March 2023")
    end

    it "lists the person's latest facilitator trainings with attendance in the hover card" do
      training = create(:event, title: "Art Facilitator Training: March 2026", facilitator_training: true,
                                start_date: Time.zone.local(2026, 3, 5, 9), end_date: Time.zone.local(2026, 3, 6, 17))
      create(:event_registration, registrant: person, event: training, status: "attended")

      get comments_and_communications_path(person_id: person.id)

      card = Nokogiri::HTML(response.body).at_css("h1 .group\\/person")
      expect(card.text).to include("Facilitator trainings")
      expect(card.text).to include("Mar 5-6, 2026")
      expect(card.text).not_to include("Art Facilitator Training")
      expect(card.text).to include("Attended")
    end

    it "labels an on-demand training by its year" do
      training = create(:event, title: "On-Demand Facilitator Training 2026", facilitator_training: true, on_demand: true,
                                start_date: Time.zone.local(2026, 1, 1, 9), end_date: Time.zone.local(2026, 12, 31, 17))
      create(:event_registration, registrant: person, event: training, status: "registered")

      get comments_and_communications_path(person_id: person.id)

      card = Nokogiri::HTML(response.body).at_css("h1 .group\\/person")
      expect(card.text).to include("On-demand 2026")
      expect(card.text).not_to include("On-Demand Facilitator Training")
      expect(card.text).not_to include("Jan 1")
    end

    it "shows the person's membership status, payment, and term in the hover card" do
      membership = create(:membership, person: person, start_date: Date.new(2026, 1, 1), end_date: Date.new(2026, 12, 31))
      create(:membership_invoice, membership: membership, start_date: Date.new(2026, 1, 1), end_date: Date.new(2026, 12, 31), cost_cents: 0)

      travel_to(Date.new(2026, 10, 21)) { get comments_and_communications_path(person_id: person.id) }

      card = Nokogiri::HTML(response.body).at_css("h1 .group\\/person")
      expect(card.text).to include("Membership")
      expect(card.text).to include("Active")
      expect(card.text).to include("Jan 1, 2026 – Dec 31, 2026")
      expect(card.text).to include("Paid")
    end

    it "says a person without a membership has none in the hover card" do
      get comments_and_communications_path(person_id: person.id)

      card = Nokogiri::HTML(response.body).at_css("h1 .group\\/person")
      expect(card.text.squish).to include("Membership None")
    end

    it "links to the person's activity history from the header" do
      person.update!(first_name: "Aisha")
      get comments_and_communications_path(person_id: person.id)

      doc = Nokogiri::HTML(response.body)
      link = doc.css("a").find { |a| a.text.strip == "Aisha's activity" }
      expect(link).to be_present
      expect(link["href"]).to eq(admin_activities_events_path(person_id: person.id, time_period: "all_time", audience: %w[visitors users staff], hide_account: "1", hide_interactions: "1"))
      everyone = doc.css("a").find { |a| a.text.strip == "View everyone" }
      expect(everyone["href"]).to eq(comments_and_communications_path)
    end

    it "renders comments and communications together in the results frame" do
      create(:comment, commentable: person, body: "Internal staff note", created_by: admin)
      create(:notification, recipient_email: "primary@example.com", email_subject: "Welcome aboard",
                            kind: "manual_log", channel: "email", recipient_role: "person", notification_type: 0)

      get comments_and_communications_path(person_id: person.id), headers: { "Turbo-Frame" => "comments_and_communications_results" }

      expect(response.body).to include("Internal staff note")
      expect(response.body).to include("Welcome aboard")
    end

    it "narrows the results frame to the one entry a date link points at" do
      comment = create(:comment, commentable: person, body: "The linked note", created_by: admin)
      create(:comment, commentable: person, body: "Another note", created_by: admin)
      notification = create(:notification, recipient_email: "primary@example.com", email_subject: "The linked email",
                                           kind: "manual_log", channel: "email", recipient_role: "person", notification_type: 0)
      frame = { "Turbo-Frame" => "comments_and_communications_results" }

      get comments_and_communications_path(person_id: person.id, comment_id: comment.id), headers: frame
      expect(response.body).to include("The linked note", "Showing one entry")
      expect(response.body).not_to include("Another note")
      expect(response.body).not_to include("The linked email")

      get comments_and_communications_path(person_id: person.id, notification_id: notification.id), headers: frame
      expect(response.body).to include("The linked email")
      expect(response.body).not_to include("The linked note")
    end

    it "groups entries by subject in the results frame when the toggle is on" do
      create(:comment, commentable: person, topic: "Scholarship", body: "A note about it", created_by: admin)
      create(:notification, recipient_email: "primary@example.com", email_subject: "Scholarship",
                            kind: "manual_log", channel: "email", recipient_role: "person", notification_type: 0)
      # An unattached communication exercises the nil-noticeable path under grouping.
      create(:notification, recipient_email: "primary@example.com", email_subject: "Loose end",
                            kind: "manual_log", channel: "email", recipient_role: "person", notification_type: 0)

      get comments_and_communications_path(person_id: person.id, group_by_subject: "1"),
          headers: { "Turbo-Frame" => "comments_and_communications_results" }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("comments_and_communications_results")
      # The comment and communication that share "Scholarship" sit under one group header.
      expect(response.body).to include("2 items")
      expect(response.body).to include("A note about it")
      expect(response.body).to include("Loose end")
    end

    it "orders grouped rows newest-first, and groups by their newest row" do
      create(:comment, commentable: person, topic: "Profile", body: "Middle in profile", created_by: admin, created_at: Time.zone.parse("2026-08-07 13:35"))
      create(:comment, commentable: person, topic: "Profile", body: "Oldest in profile", created_by: admin, created_at: Time.zone.parse("2021-09-19 17:00"))
      create(:notification, recipient_email: "primary@example.com", email_subject: "Profile", email_body_text: "Newest in profile",
                            kind: "manual_log", channel: "email", recipient_role: "person", notification_type: 0, created_at: Time.zone.parse("2026-09-20 19:13"))
      create(:notification, recipient_email: "primary@example.com", email_subject: "Alpha", email_body_text: "Newest overall",
                            kind: "manual_log", channel: "email", recipient_role: "person", notification_type: 0, created_at: Time.zone.parse("2026-09-25 09:00"))

      get comments_and_communications_path(person_id: person.id, group_by_subject: "1"),
          headers: { "Turbo-Frame" => "comments_and_communications_results" }

      body = response.body
      # Groups by newest row: Alpha (9/25) leads Profile (9/20).
      expect(body.index("Alpha")).to be < body.index("Profile")
      # Within Profile: newest, middle, oldest, top to bottom.
      newest = body.index("Newest in profile")
      middle = body.index("Middle in profile")
      oldest = body.index("Oldest in profile")
      expect(newest).to be < middle
      expect(middle).to be < oldest
    end

    it "starts the comment body flush under its topic instead of truncating it" do
      create(:comment, commentable: person, topic: "Topic line", body: "A note", created_by: admin)

      get comments_and_communications_path(person_id: person.id), headers: { "Turbo-Frame" => "comments_and_communications_results" }

      body = Nokogiri::HTML(response.body).css("div").find { |div| div.text.strip == "A note" }
      expect(body["class"]).not_to include("truncate")
      # Topic and body share one flex column, so both start at the same left edge.
      expect(body.parent["class"]).to include("flex-1")
      expect(body.parent.text).to include("Topic line")
    end

    it "puts the attached record's chip on the headline row, above the body" do
      registration = create(:event_registration, registrant: person)
      create(:comment, commentable: registration, body: "On the registration", created_by: admin)

      get comments_and_communications_path(person_id: person.id), headers: { "Turbo-Frame" => "comments_and_communications_results" }

      doc = Nokogiri::HTML(response.body)
      chip = doc.at_css("a[href='#{edit_event_registration_path(registration)}']")
      body = doc.css("div").find { |div| div.text.strip == "On the registration" }
      expect(chip).to be_present
      # The chip leads the headline row; the body follows it as a full-width line.
      expect(chip <=> body).to eq(-1)
    end

    it "links a communication's chip to its noticeable and names the record" do
      registration = create(:event_registration, registrant: person)
      notification = create(:notification, noticeable: registration, recipient_email: "primary@example.com",
                                           email_subject: "About the registration", kind: "manual_log",
                                           channel: "email", recipient_role: "person", notification_type: 0)

      get comments_and_communications_path(person_id: person.id), headers: { "Turbo-Frame" => "comments_and_communications_results" }

      doc = Nokogiri::HTML(response.body)
      chip = doc.at_css("a[href='#{edit_event_registration_path(registration)}']")
      expect(chip).to be_present
      # The registrant, then the record's own label — not a bare "##{registration.id}" fallback.
      expect(chip.text.strip).to start_with("#{person.full_name} · Registration ·")
      # The subject still reaches the communication itself.
      expect(doc.at_css("a[href='#{notification_path(notification)}']")&.text.to_s).to include("About the registration")
    end

    it "offers composers that file a note or a communication against a chosen record" do
      registration = create(:event_registration, registrant: person)

      get comments_and_communications_path(person_id: person.id)

      doc = Nokogiri::HTML(response.body)
      # Both composers list the person's records; each submits a signed GlobalID.
      expect(doc.at_css("select#commentable_sgid")).to be_present
      expect(doc.at_css("select#noticeable_sgid")).to be_present
      labels = doc.css("select#noticeable_sgid option").map(&:text)
      expect(labels).to include("Profile")
      expect(labels.any? { |label| label.start_with?("Registration ·") }).to be(true)
      expect(registration).to be_persisted
    end

    it "offers the person's form submissions, affiliations, and staff tags as targets" do
      create(:form_submission, person: person)
      create(:affiliation, person: person, organization: create(:organization, name: "Sunrise Center"))
      create(:staff_tagging, staff_taggable: person, staff_tag: create(:staff_tag, name: "VIP"))

      get comments_and_communications_path(person_id: person.id)

      labels = Nokogiri::HTML(response.body).css("select#noticeable_sgid option").map(&:text)
      expect(labels.any? { |label| label.start_with?("Form ·") }).to be(true)
      expect(labels.any? { |label| label.start_with?("Affiliation ·") }).to be(true)
      expect(labels.any? { |label| label.start_with?("Staff tag ·") }).to be(true)
    end

    it "offers the stories and story ideas the person is credited on" do
      user = create(:user, person: person)
      create(:story, author: person)
      create(:story_idea, created_by: user)

      get comments_and_communications_path(person_id: person.id)

      labels = Nokogiri::HTML(response.body).css("select#noticeable_sgid option").map(&:text)
      expect(labels.any? { |label| label.start_with?("Story ·") }).to be(true)
      expect(labels.any? { |label| label.start_with?("Story idea ·") }).to be(true)
    end

    it "offers the grants the person funds as targets" do
      create(:grant, :donated_by_person, funder: person, name: "Legacy Circle Fund")

      get comments_and_communications_path(person_id: person.id)

      labels = Nokogiri::HTML(response.body).css("select#noticeable_sgid option").map(&:text)
      expect(labels).to include("Grant · Legacy Circle Fund")
    end

    it "offers the payments naming the person as targets" do
      CheckPayment.create!(person:, amount_cents: 245_000, check_number: "1234")

      get comments_and_communications_path(person_id: person.id)

      labels = Nokogiri::HTML(response.body).css("select#noticeable_sgid option").map(&:text)
      expect(labels.any? { |label| label.start_with?("Payment · Check · $2,450") }).to be(true)
    end

    it "offers the reports and workshop records the person is credited on" do
      create(:monthly_report, author: person)
      create(:workshop_idea, author: person)
      create(:workshop_log, author: person)
      create(:workshop_variation, author: person)
      create(:workshop_variation_idea, author: person)

      get comments_and_communications_path(person_id: person.id)

      labels = Nokogiri::HTML(response.body).css("select#noticeable_sgid option").map(&:text)
      expect(labels.any? { |label| label.start_with?("Report ·") }).to be(true)
      expect(labels.any? { |label| label.start_with?("Workshop idea ·") }).to be(true)
      expect(labels.any? { |label| label.start_with?("Workshop log ·") }).to be(true)
      expect(labels.any? { |label| label.start_with?("Workshop variation ·") }).to be(true)
      expect(labels.any? { |label| label.start_with?("Workshop variation idea ·") }).to be(true)
    end

    it "files a note against a credited workshop log and surfaces it in the feed" do
      log = create(:workshop_log, author: person)

      expect {
        post person_comments_path(person), params: {
          for_person_id: person.id,
          commentable_sgid: log.to_sgid.to_s,
          comment: { body: "Followed up on this workshop log" }
        }
      }.to change(Comment, :count).by(1)

      expect(Comment.order(:created_at).last.commentable).to eq(log)

      get comments_and_communications_path(person_id: person.id),
          headers: { "Turbo-Frame" => "comments_and_communications_results" }
      expect(response.body).to include("Followed up on this workshop log")
    end

    it "files a note against a form submission and surfaces it in the feed" do
      submission = create(:form_submission, person: person)

      expect {
        post person_comments_path(person), params: {
          for_person_id: person.id,
          commentable_sgid: submission.to_sgid.to_s,
          comment: { body: "Reviewed their intake form" }
        }
      }.to change(Comment, :count).by(1)

      expect(Comment.order(:created_at).last.commentable).to eq(submission)

      get comments_and_communications_path(person_id: person.id),
          headers: { "Turbo-Frame" => "comments_and_communications_results" }
      expect(response.body).to include("Reviewed their intake form")
    end

    it "files a note against the picked record and returns to the person's feed" do
      registration = create(:event_registration, registrant: person)

      expect {
        post person_comments_path(person), params: {
          for_person_id: person.id,
          commentable_sgid: registration.to_sgid.to_s,
          comment: { body: "Called the family" }
        }
      }.to change(Comment, :count).by(1)

      logged = Comment.order(:created_at).last
      expect(logged.commentable).to eq(registration)
      expect(response).to redirect_to(comments_and_communications_path(person_id: person.id))
    end

    it "logs a communication against the picked record and returns to the feed" do
      registration = create(:event_registration, registrant: person)

      expect {
        post notifications_path, params: {
          person_id: person.id,
          for_person_id: person.id,
          noticeable_sgid: registration.to_sgid.to_s,
          notification: { channel: "phone", email_subject: "Called about the registration" }
        }
      }.to change(Notification, :count).by(1)

      logged = Notification.order(:created_at).last
      expect(logged.noticeable).to eq(registration)
      expect(logged.recipient_email).to eq(person.communications_email)
      expect(response).to redirect_to(comments_and_communications_path(person_id: person.id))
    end

    it "denies a non-admin" do
      sign_in create(:user)

      get comments_and_communications_path(person_id: person.id)

      expect(response).not_to have_http_status(:ok)
    end
  end

  describe "GET /comments_and_communications (unified, everyone)" do
    before { sign_in admin }

    it "spans comments and communications across every person" do
      other = create(:person, email: "other@example.com")
      create(:comment, commentable: person, body: "Note about primary", created_by: admin)
      create(:comment, commentable: other, body: "Note about other", created_by: admin)
      create(:notification, recipient_email: "other@example.com", email_subject: "Hello other",
                            kind: "manual_log", channel: "email", recipient_role: "person", notification_type: 0)

      get comments_and_communications_path

      expect(response).to have_http_status(:ok)
      # The everyone feed carries no add area — you filter to a person first, then
      # add from that person's feed. So no composers frame and no add picker here,
      # just the view-switcher that scopes the page to one person.
      doc = Nokogiri::HTML(response.body)
      expect(doc.at_css("[data-controller='panel-toggle']")).to be_nil
      expect(doc.at_css("turbo-frame#cc_composers")).to be_nil
      expect(doc.at_css("select#person_id")).to be_nil
      expect(doc.at_css("select#jump_person_id")).to be_present
      expect(doc.css("a").map { |a| a["href"] }.grep(/person_id=/)).to be_empty

      get comments_and_communications_path, headers: { "Turbo-Frame" => "comments_and_communications_results" }

      expect(response.body).to include("comments_and_communications_results")
      expect(response.body).to include("Note about primary")
      expect(response.body).to include("Note about other")
      expect(response.body).to include("Hello other")
    end

    it "names the person on profile comment and communication chips, with their email on hover" do
      create(:comment, commentable: person, body: "Profile note", created_by: admin)
      create(:notification, noticeable: person, recipient_email: "primary@example.com",
                            email_subject: "Profile call", kind: "manual_log",
                            channel: "email", recipient_role: "person", notification_type: 0)

      get comments_and_communications_path, headers: { "Turbo-Frame" => "comments_and_communications_results" }

      chips = Nokogiri::HTML(response.body).css("a[href='#{edit_person_path(person)}']")
      expect(chips.size).to eq(2)
      expect(chips.map { |chip| chip.text.strip }).to all(eq(person.full_name))
      expect(chips.map { |chip| chip["title"] }).to all(eq("#{person.full_name} (primary@example.com)"))
    end

    it "names whose registration, scholarship, or CE registration each chip is about" do
      registration = create(:event_registration, registrant: person)
      scholarship = create(:scholarship, recipient: create(:person))
      ce = create(:continuing_education_registration)
      [ registration, scholarship, ce ].each { |record| create(:comment, commentable: record, created_by: admin) }

      get comments_and_communications_path, headers: { "Turbo-Frame" => "comments_and_communications_results" }

      doc = Nokogiri::HTML(response.body)
      {
        edit_event_registration_path(registration) => person,
        edit_scholarship_path(scholarship) => scholarship.recipient,
        edit_continuing_education_registration_path(ce) => ce.event_registration.registrant
      }.each do |path, owner|
        chip = doc.at_css("a[href='#{path}']")
        expect(chip.text.strip).to start_with("#{owner.full_name} ·")
        expect(chip["title"]).to start_with(owner.full_name)
      end
    end

    it "names who each row is about, linking to edit that person" do
      registration = create(:event_registration, registrant: person)
      comment = create(:comment, commentable: registration, body: "Registration note", created_by: admin)
      known = create(:notification, recipient_email: "primary@example.com", email_subject: "Known contact",
                                    kind: "manual_log", channel: "email", recipient_role: "person", notification_type: 0)
      unknown = create(:notification, recipient_email: "stranger@example.com", email_subject: "Unknown contact",
                                      kind: "manual_log", channel: "email", recipient_role: "person", notification_type: 0)

      get comments_and_communications_path, headers: { "Turbo-Frame" => "comments_and_communications_results" }

      doc = Nokogiri::HTML(response.body)
      feed_link = "a[href='#{edit_person_path(person, return_to: 'comments_and_communications')}']"
      [ comment, known ].each do |entry|
        chip = doc.at_css("##{ActionView::RecordIdentifier.dom_id(entry)} #{feed_link}")
        expect(chip.text).to include(person.full_name)
      end
      expect(doc.at_css("##{ActionView::RecordIdentifier.dom_id(unknown)}").text).to include("stranger@example.com")
    end

    it "makes each row's person a one-line card with the snapshot icon, not an Edit tag" do
      comment = create(:comment, commentable: person, body: "Profile note", created_by: admin)

      get comments_and_communications_path, headers: { "Turbo-Frame" => "comments_and_communications_results" }

      row = Nokogiri::HTML(response.body).at_css("##{ActionView::RecordIdentifier.dom_id(comment)}")
      card = row.at_css("a[href='#{edit_person_path(person, return_to: 'comments_and_communications')}']")
      expect(card["target"]).to eq("_blank")
      expect(card.text).not_to match(/\bEdit\b/)
      expect(row.at_css("a[href='#{person_snapshot_path(person)}']")).to be_present
    end

    it "names the person on each row of their own feed, returning to that feed" do
      comment = create(:comment, commentable: person, body: "Profile note", created_by: admin)

      get comments_and_communications_path(person_id: person.id), headers: { "Turbo-Frame" => "comments_and_communications_results" }

      row = Nokogiri::HTML(response.body).at_css("##{ActionView::RecordIdentifier.dom_id(comment)}")
      edit_path = edit_person_path(person, return_to: "comments_and_communications", feed_person_id: person.id)
      expect(row.at_css("a[href='#{edit_path}']").text).to include(person.full_name)
      expect(row.at_css("a[href='#{person_snapshot_path(person)}']")).to be_present
    end

    it "loads a picked person's composers into the frame with their filing targets" do
      registration = create(:event_registration, registrant: person)

      get composers_comments_and_communications_path(person_id: person.id),
          headers: { "Turbo-Frame" => "cc_composers" }

      doc = Nokogiri::HTML(response.body)
      expect(doc.at_css("turbo-frame#cc_composers")).to be_present
      expect(doc.at_css("select#commentable_sgid")).to be_present
      expect(doc.at_css("select#noticeable_sgid")).to be_present
      labels = doc.css("select#noticeable_sgid option").map(&:text)
      expect(labels).to include("Profile")
      expect(labels.any? { |label| label.start_with?("Registration ·") }).to be(true)
      expect(registration).to be_persisted
    end

    it "prompts to pick a person when the composers frame loads with none" do
      get composers_comments_and_communications_path, headers: { "Turbo-Frame" => "cc_composers" }

      expect(response.body).to include("Pick a person")
      expect(Nokogiri::HTML(response.body).at_css("select#commentable_sgid")).to be_nil
    end

    it "denies a non-admin" do
      sign_in create(:user)

      get comments_and_communications_path

      expect(response).not_to have_http_status(:ok)
    end
  end

  describe "inline edit from the feed" do
    before { sign_in admin }

    it "shows an Edit control for a comment and saves changes in place" do
      comment = create(:comment, commentable: person, body: "Original note", created_by: admin)

      get comments_and_communications_path(person_id: person.id), headers: { "Turbo-Frame" => "comments_and_communications_results" }
      doc = Nokogiri::HTML(response.body)
      expect(doc.at_css("##{ActionView::RecordIdentifier.dom_id(comment)} button[data-action='edit-toggle#toggle']")&.text).to include("Edit")

      patch comment_path(comment), params: { combined: 1, comment: { body: "Updated note" } },
                                    headers: { "Accept" => "text/vnd.turbo-stream.html" }

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("text/vnd.turbo-stream.html")
      expect(response.body).to include("Updated note")
      expect(comment.reload.body).to eq("Updated note")
    end

    it "shows an Edit control for a comment whose commentable has no nested comments route (e.g. an affiliation)" do
      affiliation = create(:affiliation, person: person)
      comment = create(:comment, commentable: affiliation, body: "On the affiliation", created_by: admin)

      get comments_and_communications_path(person_id: person.id), headers: { "Turbo-Frame" => "comments_and_communications_results" }
      doc = Nokogiri::HTML(response.body)
      expect(doc.at_css("##{ActionView::RecordIdentifier.dom_id(comment)} button[data-action='edit-toggle#toggle']")&.text).to include("Edit")

      patch comment_path(comment), params: { combined: 1, comment: { body: "Updated affiliation note" } },
                                    headers: { "Accept" => "text/vnd.turbo-stream.html" }

      expect(response).to have_http_status(:ok)
      expect(comment.reload.body).to eq("Updated affiliation note")
    end

    it "moves a comment to another of the person's records and deletes one, in place" do
      user = create(:user, person: person)
      moved = create(:comment, commentable: user, body: "Meant for the profile", created_by: admin)
      doomed = create(:comment, commentable: person, body: "Filed by mistake", created_by: admin)

      get comments_and_communications_path(person_id: person.id), headers: { "Turbo-Frame" => "comments_and_communications_results" }
      doc = Nokogiri::HTML(response.body)
      picker = doc.at_css("##{ActionView::RecordIdentifier.dom_id(moved)} select[name='commentable_sgid']")
      expect(picker.at_css("option[selected]").text).to eq("User account")
      expect(doc.at_css("##{ActionView::RecordIdentifier.dom_id(doomed)} a[data-turbo-method='delete']")).to be_present

      patch comment_path(moved), params: { combined: 1, for_person_id: person.id, commentable_sgid: person.to_sgid.to_s, comment: { body: "Meant for the profile" } },
                                  headers: { "Accept" => "text/vnd.turbo-stream.html" }
      expect(moved.reload.commentable).to eq(person)
      expect(response.body).to include("Profile")

      expect {
        delete comment_path(doomed), headers: { "Accept" => "text/vnd.turbo-stream.html" }
      }.to change(Comment, :count).by(-1)
    end

    it "deletes but doesn't offer a Logged against picker on the everyone feed" do
      comment = create(:comment, commentable: person, body: "Unscoped note", created_by: admin)

      get comments_and_communications_path, headers: { "Turbo-Frame" => "comments_and_communications_results" }
      row = Nokogiri::HTML(response.body).at_css("##{ActionView::RecordIdentifier.dom_id(comment)}")
      expect(row.at_css("select[name='commentable_sgid']")).to be_nil
      expect(row.at_css("a[data-turbo-method='delete']")).to be_present
    end

    it "shows an Edit control for a communication and saves changes in place" do
      notification = create(:notification, noticeable: person, recipient_email: "primary@example.com",
                                           email_subject: "Original subject", kind: "manual_log",
                                           channel: "email", recipient_role: "person", notification_type: 0)

      get comments_and_communications_path(person_id: person.id), headers: { "Turbo-Frame" => "comments_and_communications_results" }
      doc = Nokogiri::HTML(response.body)
      expect(doc.at_css("##{ActionView::RecordIdentifier.dom_id(notification)} button[data-action='edit-toggle#toggle']")&.text).to include("Edit")

      patch notification_path(notification), params: { combined: 1, notification: { email_subject: "Updated subject" } },
                                              headers: { "Accept" => "text/vnd.turbo-stream.html" }

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("text/vnd.turbo-stream.html")
      expect(response.body).to include("Updated subject")
      expect(notification.reload.email_subject).to eq("Updated subject")
    end

    it "hides the Edit control for an automated email" do
      autoemail = create(:notification, noticeable: person, recipient_email: "primary@example.com",
                                        email_subject: "Welcome!", notification_type: 0)
      expect(autoemail.manual_log?).to be(false)

      get comments_and_communications_path(person_id: person.id), headers: { "Turbo-Frame" => "comments_and_communications_results" }

      doc = Nokogiri::HTML(response.body)
      row = doc.at_css("##{ActionView::RecordIdentifier.dom_id(autoemail)}")
      expect(row.text).to include("Welcome!")
      expect(row.at_css("button[data-action='edit-toggle#toggle']")).to be_nil
    end

    it "links an incoming row's sender chip to edit them, with the facilitator hover card" do
      organization = create(:organization, name: "Riverside Shelter")
      create(:affiliation, :facilitator, person: person, organization: organization, start_date: Date.new(2023, 3, 1))
      notification = create(:notification, :incoming, noticeable: person, recipient_email: "primary@example.com",
                                                       email_subject: "Called in", kind: "manual_log",
                                                       channel: "phone", recipient_role: "person", notification_type: 0)

      get comments_and_communications_path(person_id: person.id), headers: { "Turbo-Frame" => "comments_and_communications_results" }

      row = Nokogiri::HTML(response.body).at_css("##{ActionView::RecordIdentifier.dom_id(notification)}")
      edit_path = edit_person_path(person, return_to: "comments_and_communications", feed_person_id: person.id)
      expect(row.at_css("a[href='#{edit_path}']")).to be_present
      expect(row.text).to include("Riverside Shelter")
      expect(row.text).to include("Started March 2023")
    end

    it "shows a Responded checkbox for an incoming manual communication" do
      notification = create(:notification, :incoming, noticeable: person, recipient_email: "primary@example.com",
                                                       email_subject: "Called in", kind: "manual_log",
                                                       channel: "phone", recipient_role: "person", notification_type: 0)

      get comments_and_communications_path(person_id: person.id), headers: { "Turbo-Frame" => "comments_and_communications_results" }

      doc = Nokogiri::HTML(response.body)
      row = doc.at_css("##{ActionView::RecordIdentifier.dom_id(notification)}")
      expect(row.at_css("form##{ActionView::RecordIdentifier.dom_id(notification, :responded)} button")).to be_present
    end

    it "shows a Responded checkbox for a contact-us FYI even though it's an automated, non-editable row" do
      contact_us_fyi = create(:notification, noticeable: person, recipient_email: "primary@example.com",
                                             kind: "contact_us_fyi", email_subject: "New message from the site",
                                             notification_type: 0)
      expect(contact_us_fyi.requires_response?).to be(true)
      expect(contact_us_fyi.manual_log?).to be(false)

      get comments_and_communications_path(person_id: person.id), headers: { "Turbo-Frame" => "comments_and_communications_results" }

      doc = Nokogiri::HTML(response.body)
      row = doc.at_css("##{ActionView::RecordIdentifier.dom_id(contact_us_fyi)}")
      expect(row.at_css("form##{ActionView::RecordIdentifier.dom_id(contact_us_fyi, :responded)} button")).to be_present
      expect(row.at_css("button[data-action='edit-toggle#toggle']")).to be_nil
    end

    it "hides the responded toggle for a communication that doesn't need one" do
      notification = create(:notification, noticeable: person, recipient_email: "primary@example.com",
                                           email_subject: "FYI, no reply needed", kind: "manual_log",
                                           channel: "email", recipient_role: "person", notification_type: 0)
      expect(notification.requires_response?).to be(false)

      get comments_and_communications_path(person_id: person.id), headers: { "Turbo-Frame" => "comments_and_communications_results" }

      doc = Nokogiri::HTML(response.body)
      row = doc.at_css("##{ActionView::RecordIdentifier.dom_id(notification)}")
      expect(row.at_css("form##{ActionView::RecordIdentifier.dom_id(notification, :responded)}")).to be_nil
    end
  end

  describe "follow-up flag" do
    before { sign_in admin }

    let(:turbo_headers) { { "Turbo-Frame" => "comments_and_communications_results" } }

    it "renders a single-click flag toggle on comment and communication rows" do
      comment = create(:comment, commentable: person, body: "A note")
      notification = create(:notification, noticeable: person, recipient_email: "primary@example.com",
                                           email_subject: "A message", kind: "manual_log",
                                           channel: "email", recipient_role: "person", notification_type: 0)

      get comments_and_communications_path(person_id: person.id), headers: turbo_headers

      doc = Nokogiri::HTML(response.body)
      comment_row = doc.at_css("##{ActionView::RecordIdentifier.dom_id(comment)}")
      comm_row = doc.at_css("##{ActionView::RecordIdentifier.dom_id(notification)}")
      expect(comment_row.at_css("form##{ActionView::RecordIdentifier.dom_id(comment, :flag)} button")).to be_present
      expect(comm_row.at_css("form##{ActionView::RecordIdentifier.dom_id(notification, :flag)} button")).to be_present
    end

    it "narrows the feed to flagged entries of either kind when the Flagged filter is on" do
      flagged_comment = create(:comment, commentable: person, body: "Chase this", flagged: true)
      flagged_comm = create(:notification, :flagged, noticeable: person, recipient_email: "primary@example.com",
                                                     email_subject: "Follow up call", kind: "manual_log",
                                                     channel: "phone", recipient_role: "person", notification_type: 0)
      plain_comment = create(:comment, commentable: person, body: "Just a note")
      plain_comm = create(:notification, noticeable: person, recipient_email: "primary@example.com",
                                         email_subject: "Nothing urgent", kind: "manual_log",
                                         channel: "email", recipient_role: "person", notification_type: 0)

      get comments_and_communications_path(person_id: person.id, flagged: "1"), headers: turbo_headers

      doc = Nokogiri::HTML(response.body)
      expect(doc.at_css("##{ActionView::RecordIdentifier.dom_id(flagged_comment)}")).to be_present
      expect(doc.at_css("##{ActionView::RecordIdentifier.dom_id(flagged_comm)}")).to be_present
      expect(doc.at_css("##{ActionView::RecordIdentifier.dom_id(plain_comment)}")).to be_nil
      expect(doc.at_css("##{ActionView::RecordIdentifier.dom_id(plain_comm)}")).to be_nil
    end
  end

  describe "the combined section's link to the feed" do
    before { sign_in admin }

    it "offers one 'Comments & communications' link carrying the origin record" do
      get edit_person_path(person)

      expect(response.body).to include("Comments &amp; communications")
      expect(response.body).to include(CGI.escapeHTML(
        comments_and_communications_path(person_id: person.id, return_to_type: "Person", return_to_id: person.id)
      ))
      expect(response.body).not_to include(">Comments\n")
    end

    it "links to the registrant's feed from an event registration" do
      registration = create(:event_registration, registrant: person)

      get edit_event_registration_path(registration)

      expect(response.body).to include(CGI.escapeHTML(
        comments_and_communications_path(person_id: person.id, return_to_type: "EventRegistration", return_to_id: registration.id)
      ))
    end
  end
end
