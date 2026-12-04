# spec/requests/admin/ahoy_activities_spec.rb
require "rails_helper"

RSpec.describe "Admin::AhoyActivities", type: :request do
  let(:admin) { create(:user, super_user: true) }
  let(:user)  { create(:user, super_user: false) }

  # Minimal Ahoy data for filter assertions (only used in admin context)
  let!(:visit_for_user)  { create(:ahoy_visit, user: user, started_at: 2.days.ago) }
  let!(:visit_for_admin) { create(:ahoy_visit, user: admin, started_at: 1.day.ago) }

  let!(:auth_event) do
    create(
      :ahoy_event,
      name: "auth.login",
      user: nil,
      visit: create(:ahoy_visit, user: nil, started_at: 1.day.ago),
      time: 1.day.ago,
      properties: { "sign_in_count" => 1 }
    )
  end

  let!(:create_event) do
    create(
      :ahoy_event,
      name: "create.bookmark",
      user: user,
      visit: visit_for_user,
      resource_type: "Bookmark",
      resource_id: 123,
      time: 2.days.ago,
      properties: { "resource_id" => 123, "resource_type" => "Bookmark" }
    )
  end

  let(:index_path)  { admin_activities_events_path }          # GET /admin/activities
  let(:visits_path) { admin_activities_visits_path }   # GET /admin/activities/visits
  let(:charts_path) { admin_activities_charts_path }   # GET /admin/activities/charts

  # The events index lazy-loads its rows in a turbo frame, so row/section
  # assertions must issue the frame request (Turbo-Frame header) the browser sends.
  let(:frame_headers) { { "Turbo-Frame" => "activity_results" } }

  # The visits page lazy-loads its rows the same way, in the visit_results frame.
  let(:visits_frame_headers) { { "Turbo-Frame" => "visit_results" } }

  def filters_applied_stream(body)
    Nokogiri::HTML(body).at_css("turbo-stream[target='active_filters'] template")&.inner_html.to_s
  end

  # ============================================================
  # AS A GUEST
  # ============================================================

  context "as a guest" do
    describe "GET /admin/activities" do
      it "redirects and does not expose activity" do
        get index_path
        expect(response).to redirect_to(new_user_session_path)
      end
    end

    describe "GET /admin/activities/visits" do
      it "redirects and does not expose visits" do
        get visits_path
        expect(response).to redirect_to(new_user_session_path)
      end
    end

    describe "GET /admin/activities/charts" do
      it "redirects and does not expose charts" do
        get charts_path
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  # ============================================================
  # AS A REGULAR USER
  # ============================================================

  context "as a regular user" do
    before { sign_in user }

    describe "GET /admin/activities" do
      it "redirects to root (unauthorized)" do
        get index_path
        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to be_present
      end
    end

    describe "GET /admin/activities/visits" do
      it "redirects to root (unauthorized)" do
        get visits_path
        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to be_present
      end
    end

    describe "GET /admin/activities/charts" do
      it "redirects to root (unauthorized)" do
        get charts_path
        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to be_present
      end
    end
  end

  # ============================================================
  # AS AN ADMIN
  # ============================================================

  context "as an admin" do
    before { sign_in admin }

    describe "a change stamped with its form submission" do
      let(:submission) { create(:form_submission) }
      let!(:stamped_event) do
        create(:ahoy_event, name: "update.person", user: admin, visit: visit_for_admin, time: 1.hour.ago,
                            properties: { "form_submission_id" => submission.id })
      end

      it "links the submission from the activity list" do
        get index_path, headers: frame_headers

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(%(href="#{form_submission_path(submission)}"))
      end

      it "links the submission from the activity's detail page" do
        get admin_activities_event_path(stamped_event)

        expect(response.body).to include(%(href="#{form_submission_path(submission)}"))
      end

      it "names a since-deleted submission without a link that would 404" do
        get admin_activities_event_path(
          create(:ahoy_event, name: "update.person", user: admin, visit: visit_for_admin, time: 1.hour.ago,
                              properties: { "form_submission_id" => 999_999 })
        )

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include(%(href="#{form_submission_path(999_999)}"))
      end
    end

    describe "default filters" do
      it "shows Past month chip and Audience chips on events page" do
        get index_path
        expect(response.body).to include("Past month")
        expect(response.body).to include("Visitors")
        expect(response.body).to include("Users")
      end

      it "shows Past month chip and Audience chips on visits page" do
        get visits_path
        expect(response.body).to include("Past month")
        expect(response.body).to include("Visitors")
        expect(response.body).to include("Users")
      end

      it "shows Past month chip and Audience chips on charts page" do
        get charts_path
        expect(response.body).to include("Past month")
        expect(response.body).to include("Visitors")
        expect(response.body).to include("Users")
      end
    end

    describe "GET /admin/activities" do
      it "renders ok" do
        get index_path
        expect(response).to have_http_status(:ok)
      end

      it "advances the URL on filter submit so a refresh restores the filters" do
        get index_path

        expect(response.body).to include('data-turbo-action="advance"')
      end

      it "refreshes the filters-applied chips from the results frame, so clearing drops them" do
        get index_path, params: { event_name: "bookmark" }, headers: frame_headers
        expect(filters_applied_stream(response.body)).to include("Activity: bookmark")

        get index_path, headers: frame_headers
        expect(filters_applied_stream(response.body)).not_to include("Activity:")
      end

      it "breaks the row's user link out of the results frame" do
        get index_path, params: { visit_id: visit_for_user.id }, headers: frame_headers

        expect_frame_breakout(response.body, user_path(user))
      end

      it "links a record-less index/page view to its page, breaking out of the frame" do
        create(:ahoy_event, name: "view.tags", user: user, visit: visit_for_user,
                            time: 1.hour.ago, properties: { "page" => "index" })
        create(:ahoy_event, name: "view.events.reports", user: user, visit: visit_for_user,
                            time: 2.hours.ago)

        get index_path, params: { time_period: "all_time", audience: %w[visitors users staff], hide_interactions: "0" }, headers: frame_headers

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("activity_results")
        expect_frame_breakout(response.body, tags_path)
        expect_frame_breakout(response.body, reports_events_path)
      end

      it "shows a moved comment's old and new parents as links beside its note" do
        from = create(:person, first_name: "Ada", last_name: "Park")
        to = create(:person, first_name: "Bo", last_name: "Lee")
        comment = create(:comment, commentable: to, body: "Moved note marker")
        create(:ahoy_event, name: "update.comment", user: user, visit: visit_for_user, time: 1.hour.ago,
                            resource_type: "Comment", resource_id: comment.id,
                            properties: { "changes" => { "commentable_id" => { "before" => from.id, "after" => to.id } } })

        get index_path, params: { time_period: "all_time", audience: %w[visitors users staff], hide_interactions: "0" }, headers: frame_headers

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Moved note marker")
        expect_frame_breakout(response.body, edit_person_path(from))
        expect(response.body).to include("Ada Park")
      end

      it "filters by prefixes=auth" do
        get index_path, params: { prefixes: "auth" }, headers: frame_headers

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("auth.login")
        expect(response.body).not_to include("create.bookmark")
      end

      it "filters by visit_id" do
        get index_path, params: { visit_id: visit_for_user.id }, headers: frame_headers

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("create.bookmark")
      end

      it "hide_account excludes auth and user-record events but keeps other changelogs" do
        create(:ahoy_event, name: "update.user", user: user, visit: visit_for_user,
                            resource_type: "User", resource_id: user.id, time: 2.days.ago,
                            properties: { "resource_title" => "user_record_marker" })

        get index_path, params: { hide_account: "1", time_period: "all_time", audience: %w[visitors users staff] }, headers: frame_headers

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include("auth.login")
        expect(response.body).not_to include("user_record_marker")
        expect(response.body).to include("create.bookmark")
      end

      it "hide_interactions excludes view/print/download/search noise but keeps changelogs" do
        create(:ahoy_event, name: "view.workshop", user: user, visit: visit_for_user,
                            time: 2.days.ago, properties: { "resource_title" => "interaction_noise_marker" })

        get index_path, params: { hide_interactions: "1", time_period: "all_time", audience: %w[visitors users staff] }, headers: frame_headers

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include("interaction_noise_marker")
        expect(response.body).to include("create.bookmark")
      end

      it "defaults to including admin actors and hiding interactions" do
        create(:ahoy_event, name: "create.workshop", user: admin, visit: visit_for_admin,
                            time: 1.hour.ago, properties: { "resource_title" => "admin_actor_marker" })
        create(:ahoy_event, name: "view.workshop", user: user, visit: visit_for_user,
                            time: 1.hour.ago, properties: { "resource_title" => "interaction_default_marker" })

        get index_path, headers: frame_headers

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("admin_actor_marker")
        expect(response.body).not_to include("interaction_default_marker")
      end

      it "keeps person_id as a hidden field so the filter form stays person-scoped" do
        person = create(:person, first_name: "Ada", last_name: "Lovelace")

        get index_path, params: { person_id: person.id, time_period: "all_time" }

        expect(response).to have_http_status(:ok)
        expect(response.body).to match(/<input[^>]*type="hidden"[^>]*name="person_id"[^>]*value="#{person.id}"/)
      end

      it "titles the unscoped feed Everyone's activity under a small Analytics label" do
        get index_path

        doc = Nokogiri::HTML(response.body)
        expect(doc.at_css("h1").text.strip).to eq("Everyone's activity")
        expect(doc.css("span").map { |span| span.text.strip }).to include("Analytics")
        expect(doc.css("a").map(&:text).map(&:strip)).not_to include("View everyone")
      end

      it "titles a person-scoped feed with the person's name, showing their email on hover" do
        person = create(:person, first_name: "Aisha", last_name: "Sharma", email: "aisha@example.com")

        get index_path, params: { person_id: person.id }

        h1 = Nokogiri::HTML(response.body).at_css("h1")
        expect(h1.text.strip).to eq("Aisha Sharma's activity")
        name = h1.at_css("[title='#{person.preferred_email}']")
        expect(name.text).to eq("Aisha Sharma")
        expect(name.name).to eq("span")
      end

      it "scopes to an organization's history, titled with its name and returning to its edit page" do
        org = create(:organization, name: "Harbor House")
        other = create(:organization)
        create(:ahoy_event, name: "update.organization", visit: visit_for_admin, user: admin,
                            resource_type: "Organization", resource_id: org.id, time: 1.hour.ago,
                            properties: { "resource_title" => "harbor_update_marker" })
        create(:ahoy_event, name: "update.organization", visit: visit_for_admin, user: admin,
                            resource_type: "Organization", resource_id: other.id, time: 1.hour.ago,
                            properties: { "resource_title" => "other_org_marker" })
        story = create(:story, organization: org)
        create(:ahoy_event, name: "update.story", visit: visit_for_admin, user: admin,
                            resource_type: "Story", resource_id: story.id, time: 1.hour.ago,
                            properties: { "resource_title" => "harbor_story_marker" })

        get index_path, params: { organization_id: org.id, time_period: "all_time" }
        doc = Nokogiri::HTML(response.body)
        expect(doc.at_css("h1").text.strip).to eq("Harbor House's activity")
        expect(doc.css("a").map { |a| a["href"] }).to include(edit_organization_path(org))
        expect(response.body).to match(/<input[^>]*type="hidden"[^>]*name="organization_id"[^>]*value="#{org.id}"/)

        get index_path, params: { organization_id: org.id, time_period: "all_time" }, headers: frame_headers
        expect(response.body).to include("harbor_update_marker", "harbor_story_marker")
        expect(response.body).not_to include("other_org_marker")
      end

      it "interleaves communications logged against the organization into its history" do
        org = create(:organization, name: "Harbor House")
        other = create(:organization)
        create(:notification, noticeable: org, recipient_email: "n/a", email_subject: "Harbor call marker", created_at: 1.day.ago)
        create(:notification, noticeable: other, recipient_email: "n/a", email_subject: "Other org call marker")
        create(:ahoy_event, name: "update.organization", visit: visit_for_admin, user: admin,
                            resource_type: "Organization", resource_id: org.id, time: 2.days.ago,
                            properties: { "resource_title" => "harbor_update_marker" })

        get index_path, params: { organization_id: org.id, time_period: "all_time", audience: %w[visitors users staff] }, headers: frame_headers

        expect(response).to have_http_status(:ok)
        table_text = Nokogiri::HTML(response.body).at_css("table.responsive-table").text
        expect(table_text).to include("Harbor call marker", "harbor_update_marker")
        expect(table_text).not_to include("Other org call marker")
        expect(table_text.index("Harbor call marker")).to be < table_text.index("harbor_update_marker")
      end

      it "sorts an organization's history by activity name, communications included" do
        org = create(:organization)
        create(:notification, noticeable: org, recipient_email: "n/a", email_subject: "Org comm marker", created_at: 1.day.ago)
        create(:ahoy_event, name: "update.organization", visit: visit_for_admin, user: admin,
                            resource_type: "Organization", resource_id: org.id, time: 1.hour.ago,
                            properties: { "resource_title" => "org_update_marker" })

        get index_path, params: { organization_id: org.id, time_period: "all_time", audience: %w[visitors users staff],
                                  sort: "name", direction: "asc" }, headers: frame_headers

        doc = Nokogiri::HTML(response.body)
        table_text = doc.at_css("table.responsive-table").text
        expect(table_text.index("Org comm marker")).to be < table_text.index("org_update_marker")
        sort_hrefs = doc.css("table.responsive-table thead a").map { |a| a["href"] }
        expect(sort_hrefs).to include(a_string_including("sort=name", "organization_id=#{org.id}"))
      end

      it "hide_communications drops an organization's communications from its history" do
        org = create(:organization)
        create(:notification, noticeable: org, recipient_email: "n/a", email_subject: "Hidden org comm marker")

        get index_path, params: { organization_id: org.id, hide_communications: "1", time_period: "all_time" }, headers: frame_headers

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include("Hidden org comm marker")
      end

      it "clears a person-scoped page back to the unscoped feed with a full-page load" do
        person = create(:person)

        get index_path, params: { person_id: person.id, time_period: "all_time" }

        clear = Nokogiri::HTML(response.body).css("a").find { |a| a.text.strip == "Clear filters" }
        expect(clear["href"]).to eq(index_path)
        expect(clear["data-turbo-frame"]).to eq("_top")
        expect(clear["data-action"]).to be_nil
      end

      it "stays person-scoped (no org autochange leak) when a toggle re-submits with person_id" do
        person = create(:person, first_name: "Casey", last_name: "Scopedrow")
        org = create(:organization)
        create(:ahoy_event, name: "autochange.organization", user: nil,
                            visit: create(:ahoy_visit, user: nil, started_at: 1.day.ago),
                            resource_type: "Organization", resource_id: org.id, time: 1.hour.ago,
                            properties: { "resource_title" => "org_autochange_marker" })
        create(:ahoy_event, name: "update.person", visit: visit_for_admin,
                            resource_type: "Person", resource_id: person.id, time: 2.hours.ago,
                            properties: { "resource_type" => "Person", "resource_id" => person.id })

        get index_path, params: { person_id: person.id, time_period: "all_time", audience: %w[visitors users staff],
                                  hide_account: "1", hide_interactions: "1" }, headers: frame_headers

        expect(response).to have_http_status(:ok)
        table = Nokogiri::HTML(response.body).at_css("table.responsive-table")
        expect(table.text).to include("Casey Scopedrow")
        expect(response.body).not_to include("org_autochange_marker")
      end

      it "hide_communications drops a person's communications from the timeline" do
        person = create(:person, first_name: "Dana", last_name: "Keptrow")
        create(:notification, recipient_email: person.communications_email, email_subject: "Hidden comm marker")
        create(:ahoy_event, name: "update.person", visit: visit_for_admin,
                            resource_type: "Person", resource_id: person.id, time: 1.day.ago,
                            properties: { "resource_type" => "Person", "resource_id" => person.id })

        get index_path, params: { person_id: person.id, hide_communications: "1", time_period: "all_time", audience: %w[visitors users staff] }, headers: frame_headers

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include("Hidden comm marker")
        table = Nokogiri::HTML(response.body).at_css("table.responsive-table")
        expect(table.text).to include("Dana Keptrow")
      end

      it "filters by from/to dates" do
        get index_path,
            params: {
              from: 3.days.ago.to_date.to_s,
              to: 1.day.ago.to_date.to_s
            },
            headers: frame_headers

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("create.bookmark")
        expect(response.body).to include("auth.login")
      end

      it "filters by event name" do
        get index_path, params: { event_name: "auth.login", time_period: "all_time" }, headers: frame_headers

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("auth.login")
        expect(response.body).not_to include("create.bookmark")
      end

      it "filters by partial event name" do
        get index_path, params: { event_name: "bookmark", time_period: "all_time" }, headers: frame_headers

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("create.bookmark")
        expect(response.body).not_to include("auth.login")
      end

      it "matches a plain-language chip word to its raw action (new finds create)" do
        create(:ahoy_event, name: "update.workshop", user: nil,
                            visit: create(:ahoy_visit, user: nil, started_at: 1.day.ago),
                            time: 1.day.ago, properties: {})

        get index_path, params: { event_name: "new", time_period: "all_time", audience: %w[visitors users staff] }, headers: frame_headers

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("create.bookmark")
        expect(response.body).not_to include("update.workshop")
      end

      it "filters by hyphen-separated tokens in any order (account-auth)" do
        create(:ahoy_event, name: "auth.account_deactivated", user: nil,
                            visit: create(:ahoy_visit, user: nil, started_at: 1.day.ago),
                            time: 1.day.ago, properties: {})

        get index_path, params: { event_name: "account-auth", time_period: "all_time" }, headers: frame_headers

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("auth.account_deactivated")
        expect(response.body).not_to include("create.bookmark")
      end

      it "filters events by resource title from their properties via the activity search" do
        create(:ahoy_event, name: "view.workshop_match", user: nil,
                            visit: create(:ahoy_visit, user: nil, started_at: 1.day.ago),
                            time: 1.day.ago, properties: { "resource_title" => "Feelings Collage" })
        create(:ahoy_event, name: "view.workshop_miss", user: nil,
                            visit: create(:ahoy_visit, user: nil, started_at: 1.day.ago),
                            time: 1.day.ago, properties: { "resource_title" => "Anger Masks" })

        get index_path, params: { event_name: "feelings", time_period: "all_time", audience: %w[visitors users staff], hide_interactions: "0" }, headers: frame_headers

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("view.workshop_match")
        expect(response.body).not_to include("view.workshop_miss")
      end

      it "surfaces an activity search chip in the applied filters" do
        get index_path, params: { event_name: "Feelings Collage" }

        expect(response.body).to include("Activity: Feelings Collage")
      end

      it "sorts events by activity name" do
        get index_path, params: { sort: "name", direction: "asc", time_period: "all_time", audience: %w[visitors users staff] }, headers: frame_headers

        expect(response).to have_http_status(:ok)
        expect(response.body.index("auth.login")).to be < response.body.index("create.bookmark")
      end

      it "filters by person with a lookup that jumps to that person's activity" do
        get index_path

        picker = Nokogiri::HTML(response.body).at_css("select#jump_person_id")
        expect(picker["data-controller"]).to eq("remote-select navigate-select")
        expect(picker["data-remote-select-model-value"]).to eq("person")
        expect(CGI.unescape(picker["data-navigate-select-url-template-value"])).to include("person_id=__ID__")
        expect(response.body).not_to include('name="user_search"')
      end

      it "keeps password managers out of the filter text boxes" do
        get index_path

        doc = Nokogiri::HTML(response.body)
        %w[event_name props visit_id].each do |name|
          field = doc.at_css("input[name='#{name}']")
          expect(field["data-lpignore"]).to eq("true"), "expected #{name} to opt out of LastPass"
          expect(field["data-1p-ignore"]).to eq("true")
        end
      end

      it "preselects the scoped person in the lookup" do
        person = create(:person)

        get index_path, params: { person_id: person.id }

        selected = Nokogiri::HTML(response.body).at_css("select#jump_person_id option[selected]")
        expect(selected.text).to eq(person.full_name)
      end

      it "filters by person_id to the person, their user, and associated data" do
        person = create(:person, first_name: "Robin", last_name: "Historyrow")
        payment = create(:payment, person: person)
        unrelated_person = create(:person, first_name: "Jordan", last_name: "Unrelatedrow")

        create(:ahoy_event, name: "update.person", visit: visit_for_admin,
                            resource_type: "Person", resource_id: person.id, time: 1.day.ago,
                            properties: { "resource_type" => "Person", "resource_id" => person.id })
        create(:ahoy_event, name: "update.user", visit: visit_for_admin,
                            resource_type: "User", resource_id: person.user.id, time: 1.day.ago,
                            properties: { "resource_type" => "User", "resource_id" => person.user.id })
        create(:ahoy_event, name: "create.payment", visit: visit_for_admin,
                            resource_type: "Payment", resource_id: payment.id, time: 1.day.ago,
                            properties: { "resource_type" => "Payment", "resource_id" => payment.id, "resource_title" => "payment_history_row" })
        create(:ahoy_event, name: "update.person", visit: visit_for_admin,
                            resource_type: "Person", resource_id: unrelated_person.id, time: 1.day.ago,
                            properties: { "resource_type" => "Person", "resource_id" => unrelated_person.id })

        get index_path, params: { person_id: person.id, time_period: "all_time", audience: %w[visitors users staff] }, headers: frame_headers

        expect(response).to have_http_status(:ok)
        table = Nokogiri::HTML(response.body).at_css("table.responsive-table")
        expect(table.text).to include("Robin Historyrow")
        expect(table.text).to include("Robin Historyrow (user)")
        expect(response.body).to include("payment_history_row")
        expect(response.body).not_to include("Jordan Unrelatedrow")
      end

      it "surfaces a user chip in the applied filters when user_id is set" do
        get index_path, params: { user_id: user.id, time_period: "all_time" }

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("User: #{user.full_name}")
        expect(response.body).to include(user_path(user))
      end

      it "surfaces a person chip in the applied filters when person_id is set" do
        person = create(:person, first_name: "Ada", last_name: "Lovelace")

        get index_path, params: { person_id: person.id, time_period: "all_time", audience: %w[visitors users staff] }

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Person: #{person.name}")
      end

      it "heads a person-scoped page with the person and a link to their comments and communications" do
        person = create(:person, first_name: "Ada", last_name: "Lovelace")

        get index_path, params: { person_id: person.id, time_period: "all_time", audience: %w[visitors users staff] }

        doc = Nokogiri::HTML(response.body)
        expect(doc.at_css("h1").text).to include("Ada Lovelace")
        link = doc.css("a").find { |a| a.text.strip == "Ada's comments & communications" }
        expect(link["href"]).to eq(comments_and_communications_path(person_id: person.id))
        profile = doc.css("a").find { |a| a.text.strip == "Ada's profile" }
        expect(profile["href"]).to eq(person_path(person))
        everyone = doc.css("a").find { |a| a.text.strip == "View everyone" }
        expect(everyone["href"]).to eq(admin_activities_events_path)
      end

      it "shows a back-to-person eyebrow (not Admin) when scoped to a person" do
        person = create(:person, first_name: "Ada", last_name: "Lovelace")

        get index_path, params: { person_id: person.id, time_period: "all_time", audience: %w[visitors users staff] }

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(edit_person_path(person))
      end

      it "interleaves the person's communications and activity events in one timeline" do
        person = create(:person, first_name: "Zelda", last_name: "Timelinerow")
        create(:notification, recipient_email: person.communications_email,
                              email_subject: "Comms row marker xyz", created_at: 1.day.ago)
        create(:ahoy_event, name: "update.person", visit: visit_for_admin,
                            resource_type: "Person", resource_id: person.id, time: 2.days.ago,
                            properties: { "resource_type" => "Person", "resource_id" => person.id })

        get index_path, params: { person_id: person.id, time_period: "all_time", audience: %w[visitors users staff] }, headers: frame_headers

        expect(response).to have_http_status(:ok)
        # Both streams render in the same activities table (no separate panel).
        table_text = Nokogiri::HTML(response.body).at_css("table.responsive-table").text
        expect(table_text).to include("Comms row marker xyz")
        expect(table_text).to include("Zelda Timelinerow")
        # The communication row reads as a human Sent/Received chip, not the raw name.
        expect(response.body).to include("Communication")
        expect(response.body).to include("Sent")
        expect(response.body).not_to include("communication.sent")
        # Newer communication sorts above the older activity event.
        expect(table_text.index("Comms row marker xyz")).to be < table_text.index("Zelda Timelinerow")
      end

      it "sorts the person's timeline oldest first, communications included" do
        person = create(:person, first_name: "Olive", last_name: "Sortrow")
        create(:notification, recipient_email: person.communications_email,
                              email_subject: "Newer comm marker", created_at: 1.day.ago)
        create(:ahoy_event, name: "update.person", visit: visit_for_admin,
                            resource_type: "Person", resource_id: person.id, time: 2.days.ago,
                            properties: { "resource_type" => "Person", "resource_id" => person.id })

        get index_path, params: { person_id: person.id, time_period: "all_time", audience: %w[visitors users staff],
                                  sort: "time", direction: "asc" }, headers: frame_headers

        doc = Nokogiri::HTML(response.body)
        table_text = doc.at_css("table.responsive-table").text
        expect(table_text.index("Olive Sortrow")).to be < table_text.index("Newer comm marker")
        sort_hrefs = doc.css("table.responsive-table thead a").map { |a| a["href"] }
        expect(sort_hrefs).to include(a_string_including("sort=user", "person_id=#{person.id}"))
      end

      it "labels an incoming communication as Received" do
        person = create(:person)
        create(:notification, :incoming, recipient_email: person.communications_email, email_subject: "Inbound note")

        get index_path, params: { person_id: person.id, time_period: "all_time",
                                  audience: %w[visitors users staff] }, headers: frame_headers

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Received")
      end

      it "activity name search matches the communication's synthetic name (direction-aware)" do
        person = create(:person)
        create(:notification, :incoming, recipient_email: person.communications_email, email_subject: "Incoming note")
        create(:notification, recipient_email: person.communications_email, email_subject: "Outgoing note")

        get index_path, params: { person_id: person.id, time_period: "all_time",
                                  audience: %w[visitors users staff], event_name: "communication received" },
            headers: frame_headers

        # "received" matches only the incoming communication (communication.received).
        expect(response.body).to include("Incoming note")
        expect(response.body).not_to include("Outgoing note")
      end

      it "props search matches communication subject and body" do
        person = create(:person)
        create(:notification, recipient_email: person.communications_email,
                              email_subject: "Subject one", email_body_text: "needle in the body")
        create(:notification, recipient_email: person.communications_email,
                              email_subject: "unrelated", email_body_text: "nothing here")

        get index_path, params: { person_id: person.id, time_period: "all_time",
                                  audience: %w[visitors users staff], props: "needle" },
            headers: frame_headers

        expect(response.body).to include("Subject one")
        expect(response.body).not_to include("unrelated")
      end

      it "prefixes filter includes communications only via the communication prefix" do
        person = create(:person)
        create(:notification, recipient_email: person.communications_email, email_subject: "Comm marker")

        get index_path, params: { person_id: person.id, time_period: "all_time",
                                  audience: %w[visitors users staff], prefixes: "communication" },
            headers: frame_headers
        expect(response.body).to include("Comm marker")

        get index_path, params: { person_id: person.id, time_period: "all_time",
                                  audience: %w[visitors users staff], prefixes: "create" },
            headers: frame_headers
        expect(response.body).not_to include("Comm marker")
      end

      it "filters communications by resource on their noticeable record" do
        person = create(:person)
        registration = create(:event_registration, registrant: person)
        create(:notification, recipient_email: person.communications_email,
                              noticeable: registration, email_subject: "Registration comm marker")
        create(:notification, recipient_email: person.communications_email,
                              noticeable: person.user, email_subject: "User comm marker")

        get index_path, params: { person_id: person.id, time_period: "all_time",
                                  audience: %w[visitors users staff],
                                  resource_type: "EventRegistration", resource_id: registration.id },
            headers: frame_headers

        expect(response.body).to include("Registration comm marker")
        expect(response.body).not_to include("User comm marker")
      end

      it "excludes communications when a visit_id filter is set (no visit to prove)" do
        person = create(:person)
        create(:notification, recipient_email: person.communications_email, email_subject: "Hidden by visit filter")

        get index_path, params: { person_id: person.id, time_period: "all_time",
                                  audience: %w[visitors users staff], visit_id: visit_for_admin.id },
            headers: frame_headers

        expect(response.body).not_to include("Hidden by visit filter")
      end

      it "surfaces the person's attendance time entries on the activities page" do
        person = create(:person)
        event = create(:event, title: "Attendance marker event")
        registration = create(:event_registration, registrant: person, event: event)
        create(:event_attendance_time_entry, event_registration: registration)

        get index_path, params: { person_id: person.id, time_period: "all_time", audience: %w[visitors users staff] }, headers: frame_headers

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Attendance time entries")
        expect(response.body).to include("Attendance marker event")
      end
    end

    describe "GET /admin/activities/visits" do
      it "advances the URL on filter submit so a refresh restores the filters" do
        get visits_path

        expect(response.body).to include('data-turbo-action="advance"')
      end

      it "renders the shell ok on a full-page load" do
        get visits_path
        expect(response).to have_http_status(:ok)
      end

      it "refreshes the filters-applied chips from the results frame, so clearing drops them" do
        get visits_path, params: { ip: "10.0.0.1" }, headers: visits_frame_headers
        expect(filters_applied_stream(response.body)).to include("IP: 10.0.0.1")

        get visits_path, headers: visits_frame_headers
        expect(filters_applied_stream(response.body)).not_to include("IP:")
      end

      it "filters visits by user_id" do
        get visits_path, params: { user_id: user.id }, headers: visits_frame_headers

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(user.full_name)
      end

      it "breaks the visit's user and activities-count links out of the results frame" do
        get visits_path, params: { user_id: user.id }, headers: visits_frame_headers

        expect_frame_breakout(response.body, user_path(user))
        expect_frame_breakout(response.body, "visit_id=#{visit_for_user.id}")
      end

      it "filters visits by visit_id" do
        get visits_path, params: { visit_id: visit_for_user.id }, headers: visits_frame_headers

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(visit_for_user.id.to_s)
      end

      it "filters visits by free-text user search" do
        rudy = create(:user, :with_person)
        rudy.person.update!(first_name: "Rudy", last_name: "Hernandez")
        create(:ahoy_visit, user: rudy, started_at: 1.day.ago)

        other = create(:user, :with_person)
        other.person.update!(first_name: "Zoltan", last_name: "Nonmatch")
        create(:ahoy_visit, user: other, started_at: 1.day.ago)

        get visits_path, params: { user_search: "Hernandez", time_period: "all_time", audience: %w[visitors users staff] }, headers: visits_frame_headers

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Rudy Hernandez")
        expect(response.body).not_to include("Zoltan Nonmatch")
      end

      it "filters visits by from/to dates" do
        get visits_path,
            params: {
              from: 3.days.ago.to_date.to_s,
              to: 1.day.ago.to_date.to_s
            },
            headers: visits_frame_headers

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(visit_for_user.id.to_s)
      end

      it "filters visits by IP address (exact match)" do
        create(:ahoy_visit, ip: "203.0.113.9", started_at: 1.day.ago)
        create(:ahoy_visit, ip: "198.51.100.1", started_at: 1.day.ago)

        get visits_path, params: { ip: "203.0.113.9", time_period: "all_time", audience: %w[visitors users staff] }, headers: visits_frame_headers

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("203.0.113.9")
        expect(response.body).not_to include("198.51.100.1")
      end

      it "filters visits by user agent (partial match)" do
        match = create(:ahoy_visit, user_agent: "Mozilla/5.0 iPhone Safari", started_at: 1.day.ago)
        miss  = create(:ahoy_visit, user_agent: "Mozilla/5.0 Windows Edge", started_at: 1.day.ago)

        get visits_path, params: { user_agent: "iPhone", time_period: "all_time", audience: %w[visitors users staff] }, headers: visits_frame_headers

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(match.user_agent)
        expect(response.body).not_to include(miss.user_agent)
      end

      it "surfaces IP and user agent chips in the applied filters" do
        get visits_path, params: { ip: "203.0.113.9", user_agent: "iPhone" }

        expect(response.body).to include("IP: 203.0.113.9")
        expect(response.body).to include("User agent: iPhone")
      end

      it "sorts visits by events count ascending" do
        get visits_path, params: { sort: "events_count", direction: "asc", time_period: "all_time", audience: %w[visitors users staff] }, headers: visits_frame_headers

        expect(response).to have_http_status(:ok)
      end

      it "sorts visits by session duration" do
        get visits_path, params: { sort: "duration", direction: "desc", time_period: "all_time", audience: %w[visitors users staff] }, headers: visits_frame_headers

        expect(response).to have_http_status(:ok)
      end
    end

    describe "GET /admin/activities/charts" do
      it "renders ok" do
        get charts_path
        expect(response).to have_http_status(:ok)
      end

      it "always renders chart titles even with no data" do
        get charts_path, params: { time_period: "all_time" }
        body = response.body

        [
          "Workshop search: category types",
          "Workshop search: categories",
          "Workshop search: sectors",
          "Workshop search: titles",
          "Workshop search: authors",
          "Workshop search: full-text",
          "Workshop search: windows audiences",
          "Workshop search: no results",
          "Workshop discovery funnel",
          "Content types people view most",
          "Content types printed most",
          "How users discover content",
          "Search-to-view conversion"
        ].each do |title|
          expect(body).to include(title), "Expected chart title '#{title}' to be present"
        end
      end

      describe "content creation cards" do
        def content_row(card, label)
          card_node = Nokogiri::HTML(response.body).css("h3").find { |h| h.text.strip == card }.parent
          card_node.css("li").find { |li| li.text.include?(label) }
        end

        def content_count(card, label)
          content_row(card, label).at_css("span").text.strip
        end

        it "credits content to the user or admin card so the two add up to the total" do
          create(:bookmark, user: user)
          create(:bookmark, user: admin)
          create(:bookmark, user: admin)

          get charts_path

          expect(content_count("User-generated content", "Bookmarks")).to eq("1")
          expect(content_count("Admin-generated content", "Bookmarks")).to eq("2")
          expect(content_count("Total content created", "Bookmarks")).to eq("3")
        end

        it "shows admin-made content even though the default audience excludes staff" do
          create(:event, created_by: admin)

          get charts_path

          expect(content_count("Admin-generated content", "Events")).to eq("1")
          expect(content_count("Total content created", "Events")).to eq("1")
        end

        it "notes promoted and unpromoted ideas on the user card" do
          facilitator = create(:user, :with_person)
          workshop = create(:workshop, created_by: admin)
          idea = create(:story_idea, created_by: facilitator, workshop: workshop)
          create(:story, created_by: admin, author: facilitator.person, story_idea: idea, workshop: workshop)
          create(:story_idea, created_by: facilitator, workshop: workshop)

          get charts_path

          stories = content_row("User-generated content", "Stories")
          expect(stories.at_css("span").text.strip).to eq("2")
          expect(stories.text.squish).to include("(incl 1 promoted and 1 unpromoted ideas)")
          expect(content_count("Admin-generated content", "Stories")).to eq("0")
        end

        it "only counts content inside the selected time period" do
          create(:bookmark, user: user, created_at: 2.months.ago)
          create(:bookmark, user: user)

          get charts_path, params: { time_period: "past_month" }
          expect(content_count("Total content created", "Bookmarks")).to eq("1")

          get charts_path, params: { time_period: "all_time" }
          expect(content_count("Total content created", "Bookmarks")).to eq("2")
        end
      end
    end

    # ==============================================================
    # Charts with populated data
    # ==============================================================

    describe "GET /admin/activities/charts with event data" do
      let(:visit) { create(:ahoy_visit, user: user, started_at: 2.days.ago) }

      let(:category_type) { create(:category_type, :published, name: "ArtType") }
      let(:category)      { create(:category, :published, name: "Drawing", category_type: category_type) }
      let(:sector)        { create(:sector, :published, name: "Domestic Violence") }
      let(:windows_type)  { create(:windows_type, :adult) }

      let!(:filter_event) do
        create(
          :ahoy_event,
          name: "filter.workshops",
          user: user,
          visit: visit,
          time: 2.days.ago,
          properties: {
            "resource_type" => "Workshop",
            "result_count" => 5,
            "filters" => {
              "categories" => [ { "id" => category.id, "name" => category.name, "type" => category_type.name } ],
              "sectors" => [ { "id" => sector.id, "name" => sector.name } ],
              "windows_types" => [ { "id" => windows_type.id, "name" => windows_type.name } ]
            }
          }
        )
      end

      let!(:search_event) do
        create(
          :ahoy_event,
          name: "search.workshops",
          user: user,
          visit: visit,
          time: 2.days.ago,
          properties: {
            "resource_type" => "Workshop",
            "result_count" => 3,
            "keywords" => { "title" => "self care", "author" => "fabian", "full_text" => "anxiety" },
            "filters" => {
              "categories" => [ { "id" => category.id, "name" => category.name, "type" => category_type.name } ],
              "sectors" => [ { "id" => sector.id, "name" => sector.name } ],
              "windows_types" => [ { "id" => windows_type.id, "name" => windows_type.name } ]
            }
          }
        )
      end

      let!(:zero_result_event) do
        create(
          :ahoy_event,
          name: "search_zero.workshops",
          user: user,
          visit: visit,
          time: 2.days.ago,
          properties: {
            "resource_type" => "Workshop",
            "result_count" => 0,
            "query" => "music therapy",
            "keywords" => { "full_text" => "music therapy" }
          }
        )
      end

      let!(:view_workshop_event) do
        create(
          :ahoy_event,
          name: "view.workshop",
          user: user,
          visit: visit,
          resource_type: "Workshop",
          resource_id: 1,
          time: 2.days.ago,
          properties: { "resource_type" => "Workshop", "resource_id" => 1 }
        )
      end

      let!(:view_resource_event) do
        create(
          :ahoy_event,
          name: "view.resource",
          user: user,
          visit: visit,
          resource_type: "Resource",
          resource_id: 1,
          time: 2.days.ago,
          properties: { "resource_type" => "Resource", "resource_id" => 1 }
        )
      end

      let!(:print_event) do
        create(
          :ahoy_event,
          name: "print.workshop",
          user: user,
          visit: visit,
          resource_type: "Workshop",
          resource_id: 1,
          time: 2.days.ago,
          properties: { "resource_type" => "Workshop", "resource_id" => 1 }
        )
      end

      let!(:tagging_event) do
        create(
          :ahoy_event,
          name: "search.taggings",
          user: user,
          visit: visit,
          time: 2.days.ago,
          properties: {
            "sectors" => [ sector.name ],
            "categories" => [ category.name ],
            "page_result_count" => 10
          }
        )
      end

      it "renders charts page successfully" do
        get charts_path, params: { time_period: "all_time" }
        expect(response).to have_http_status(:ok)
      end

      it "populates workshop filter charts with category, sector, and windows type data" do
        get charts_path, params: { time_period: "all_time" }
        body = response.body

        expect(body).to include(category_type.name)
        expect(body).to include(category.name)
        expect(body).to include(sector.name)
        expect(body).to include(windows_type.short_name)
      end

      it "populates workshop keyword search charts" do
        get charts_path, params: { time_period: "all_time" }
        body = response.body

        expect(body).to include("self care")
        expect(body).to include("fabian")
        expect(body).to include("anxiety")
      end

      it "populates zero-result search chart" do
        get charts_path, params: { time_period: "all_time" }
        expect(response.body).to include("music therapy")
      end

      it "populates content type view pie chart with multiple types" do
        get charts_path, params: { time_period: "all_time" }
        body = response.body

        expect(body).to include("workshop")
        expect(body).to include("resource")
      end

      it "populates tagging charts with sector and category names" do
        get charts_path, params: { time_period: "all_time" }
        body = response.body

        expect(body).to include(sector.name)
        expect(body).to include(category.name)
      end
    end

    # ==============================================================
    # Audience filtering
    # ==============================================================

    describe "charts audience filtering" do
      let(:regular_user) { create(:user, super_user: false, first_name: "Regular", last_name: "Person") }
      let(:staff_user)   { create(:user, super_user: true, first_name: "Staff", last_name: "Admin") }

      let(:visitor_visit) { create(:ahoy_visit, user: nil, started_at: 2.days.ago) }
      let(:user_visit)    { create(:ahoy_visit, user: regular_user, started_at: 2.days.ago) }
      let(:staff_visit)   { create(:ahoy_visit, user: staff_user, started_at: 2.days.ago) }

      let!(:visitor_event) do
        create(:ahoy_event, name: "view.workshop", user: nil, visit: visitor_visit,
               time: 2.days.ago, properties: { "resource_type" => "Workshop" })
      end

      let!(:user_event) do
        create(:ahoy_event, name: "view.workshop", user: regular_user, visit: user_visit,
               time: 2.days.ago, properties: { "resource_type" => "Workshop" })
      end

      let!(:staff_event) do
        create(:ahoy_event, name: "view.workshop", user: staff_user, visit: staff_visit,
               time: 2.days.ago, properties: { "resource_type" => "Workshop" })
      end

      it "visitors-only renders successfully" do
        get charts_path, params: { time_period: "all_time", audience: [ "visitors" ] }

        expect(response).to have_http_status(:ok)
        # Should not show the authenticated/public split hint since all visits are public
        expect(response.body).not_to include("authenticated · ")
      end

      it "users-only excludes visitor data from response" do
        get charts_path, params: { time_period: "all_time", audience: [ "users" ] }

        expect(response).to have_http_status(:ok)
        body = response.body
        # Non-admin only label should be shown
        expect(body).to include("Non-admin only")
      end

      it "staff-only shows admin-only label" do
        get charts_path, params: { time_period: "all_time", audience: [ "staff" ] }

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Admin only")
      end

      it "all audiences renders without audience restriction labels" do
        get charts_path, params: { time_period: "all_time", audience: %w[visitors users staff] }

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include("Non-admin only")
        expect(response.body).not_to include("Admin only")
      end

      it "filters workshop search data by audience" do
        create(:ahoy_event, name: "search.workshops", user: regular_user, visit: user_visit,
               time: 2.days.ago, properties: {
                 "resource_type" => "Workshop", "result_count" => 1,
                 "keywords" => { "title" => "unique_user_search_xyz" },
                 "filters" => { "categories" => [], "sectors" => [], "windows_types" => [] }
               })

        get charts_path, params: { time_period: "all_time", audience: [ "visitors" ] }
        expect(response.body).not_to include("unique_user_search_xyz")

        get charts_path, params: { time_period: "all_time", audience: [ "users" ] }
        expect(response.body).to include("unique_user_search_xyz")
      end

      it "filters tagging data by audience" do
        create(:ahoy_event, name: "search.taggings", user: regular_user, visit: user_visit,
               time: 2.days.ago, properties: {
                 "sectors" => [ "AudienceTestSector" ], "categories" => [], "page_result_count" => 5
               })

        get charts_path, params: { time_period: "all_time", audience: [ "visitors" ] }
        expect(response.body).not_to include("AudienceTestSector")

        get charts_path, params: { time_period: "all_time", audience: [ "users" ] }
        expect(response.body).to include("AudienceTestSector")
      end

      it "visitors-only shows no top engaged users" do
        get charts_path, params: { time_period: "all_time", audience: [ "visitors" ] }

        # Top users by activity chart should have no user names since visitors are anonymous
        expect(response.body).not_to include(regular_user.full_name)
        expect(response.body).not_to include(staff_user.full_name)
      end

      it "users-only portal metrics exclude staff" do
        get charts_path, params: { time_period: "all_time", audience: [ "users" ] }

        body = response.body
        expect(body).to include("Non-admin only")
        # User count should match non-admin count
        non_admin_count = User.where(super_user: false).count
        expect(body).to include(non_admin_count.to_s)
      end
    end

    # ==============================================================
    # Time period filtering
    # ==============================================================

    describe "charts time period filtering" do
      let(:recent_visit) { create(:ahoy_visit, user: user, started_at: 2.days.ago) }
      let(:old_visit)    { create(:ahoy_visit, user: user, started_at: 2.months.ago) }

      let!(:recent_event) do
        create(:ahoy_event, name: "view.workshop", user: user, visit: recent_visit,
               time: 2.days.ago, properties: { "resource_type" => "Workshop", "resource_title" => "RecentWorkshop" })
      end

      let!(:old_event) do
        create(:ahoy_event, name: "view.workshop", user: user, visit: old_visit,
               time: 2.months.ago, properties: { "resource_type" => "Workshop", "resource_title" => "OldWorkshop" })
      end

      it "past_week renders successfully" do
        get charts_path, params: { time_period: "past_week", audience: %w[visitors users staff] }
        expect(response).to have_http_status(:ok)
      end

      it "all_time renders successfully" do
        get charts_path, params: { time_period: "all_time", audience: %w[visitors users staff] }
        expect(response).to have_http_status(:ok)
      end

      it "time filter applies to workshop search charts" do
        create(:ahoy_event, name: "search.workshops", user: user, visit: recent_visit,
               time: 2.days.ago, properties: {
                 "resource_type" => "Workshop", "result_count" => 1,
                 "keywords" => { "title" => "recent_search_term_abc" },
                 "filters" => { "categories" => [], "sectors" => [], "windows_types" => [] }
               })
        create(:ahoy_event, name: "search.workshops", user: user, visit: old_visit,
               time: 2.months.ago, properties: {
                 "resource_type" => "Workshop", "result_count" => 1,
                 "keywords" => { "title" => "old_search_term_xyz" },
                 "filters" => { "categories" => [], "sectors" => [], "windows_types" => [] }
               })

        get charts_path, params: { time_period: "past_week", audience: %w[visitors users staff] }
        expect(response.body).to include("recent_search_term_abc")
        expect(response.body).not_to include("old_search_term_xyz")
      end

      it "time filter applies to tagging charts" do
        create(:ahoy_event, name: "search.taggings", user: user, visit: recent_visit,
               time: 2.days.ago, properties: {
                 "sectors" => [ "RecentSectorXyz" ], "categories" => [], "page_result_count" => 5
               })
        create(:ahoy_event, name: "search.taggings", user: user, visit: old_visit,
               time: 2.months.ago, properties: {
                 "sectors" => [ "OldSectorXyz" ], "categories" => [], "page_result_count" => 3
               })

        get charts_path, params: { time_period: "past_week", audience: %w[visitors users staff] }
        expect(response.body).to include("RecentSectorXyz")
        expect(response.body).not_to include("OldSectorXyz")
      end

      it "time filter applies to zero-result searches" do
        create(:ahoy_event, name: "search_zero.workshops", user: user, visit: recent_visit,
               time: 2.days.ago, properties: {
                 "resource_type" => "Workshop", "result_count" => 0,
                 "query" => "recent_zero_query"
               })
        create(:ahoy_event, name: "search_zero.workshops", user: user, visit: old_visit,
               time: 2.months.ago, properties: {
                 "resource_type" => "Workshop", "result_count" => 0,
                 "query" => "old_zero_query"
               })

        get charts_path, params: { time_period: "past_week", audience: %w[visitors users staff] }
        expect(response.body).to include("recent_zero_query")
        expect(response.body).not_to include("old_zero_query")
      end
    end

    # ==============================================================
    # Combined audience + time filtering
    # ==============================================================

    describe "charts combined audience and time filtering" do
      let(:regular_user) { create(:user, super_user: false) }
      let(:recent_user_visit)    { create(:ahoy_visit, user: regular_user, started_at: 2.days.ago) }
      let(:recent_visitor_visit) { create(:ahoy_visit, user: nil, started_at: 2.days.ago) }
      let(:old_user_visit)       { create(:ahoy_visit, user: regular_user, started_at: 2.months.ago) }

      let!(:recent_user_search) do
        create(:ahoy_event, name: "search.workshops", user: regular_user, visit: recent_user_visit,
               time: 2.days.ago, properties: {
                 "resource_type" => "Workshop", "result_count" => 1,
                 "keywords" => { "title" => "combined_user_recent" },
                 "filters" => { "categories" => [], "sectors" => [], "windows_types" => [] }
               })
      end

      let!(:recent_visitor_search) do
        create(:ahoy_event, name: "search.workshops", user: nil, visit: recent_visitor_visit,
               time: 2.days.ago, properties: {
                 "resource_type" => "Workshop", "result_count" => 1,
                 "keywords" => { "title" => "combined_visitor_recent" },
                 "filters" => { "categories" => [], "sectors" => [], "windows_types" => [] }
               })
      end

      let!(:old_user_search) do
        create(:ahoy_event, name: "search.workshops", user: regular_user, visit: old_user_visit,
               time: 2.months.ago, properties: {
                 "resource_type" => "Workshop", "result_count" => 1,
                 "keywords" => { "title" => "combined_user_old" },
                 "filters" => { "categories" => [], "sectors" => [], "windows_types" => [] }
               })
      end

      it "users + past_week includes only recent user data" do
        get charts_path, params: { time_period: "past_week", audience: [ "users" ] }

        body = response.body
        expect(body).to include("combined_user_recent")
        expect(body).not_to include("combined_visitor_recent")
        expect(body).not_to include("combined_user_old")
      end

      it "visitors + past_week includes only recent visitor data" do
        get charts_path, params: { time_period: "past_week", audience: [ "visitors" ] }

        body = response.body
        expect(body).to include("combined_visitor_recent")
        expect(body).not_to include("combined_user_recent")
        expect(body).not_to include("combined_user_old")
      end

      it "all audiences + all_time includes everything" do
        get charts_path, params: { time_period: "all_time", audience: %w[visitors users staff] }

        body = response.body
        expect(body).to include("combined_user_recent")
        expect(body).to include("combined_visitor_recent")
        expect(body).to include("combined_user_old")
      end
    end
  end
end
