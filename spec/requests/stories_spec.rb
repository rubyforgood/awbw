require "rails_helper"

RSpec.describe "/stories", type: :request do
  let(:admin)        { create(:user, :admin) }
  let(:regular_user) { create(:user, :member) }

  let(:windows_type) { create(:windows_type) }
  let(:workshop)     { create(:workshop) }
  let(:organization) { create(:organization) }

  let(:base_attributes) do
    {
      title: "Story #{SecureRandom.hex(4)}",
      rhino_body: "<p>Once upon a time...</p>",
      windows_type_id: windows_type.id,
      story_workshops_attributes: [ { workshop_id: workshop.id } ],
      organization_id: organization.id,
      created_by_id: admin.id,
      updated_by_id: admin.id
    }
  end

  let!(:published_story) do
    Story.create!(base_attributes.merge(
      title: "Story #{SecureRandom.hex(4)}",
      published: true
    ))
  end

  let!(:public_story) do
    create(:story, :published, :publicly_visible)
  end

  let!(:private_story) do
    Story.create!(base_attributes.merge(
      title: "Story #{SecureRandom.hex(4)}",
      published: false,
      publicly_visible: false
    ))
  end

  # Published AND publicly visible, but funder-only — so it must still stay out
  # of every general-audience listing despite the public flags.
  let!(:funder_only_story) do
    create(:story, :published, :publicly_visible, :funder_only, title: "Funder Only #{SecureRandom.hex(4)}")
  end

  # ==========================================================
  # ADMIN
  # ==========================================================
  describe "as admin" do
    before { sign_in admin }

    describe "GET /index" do
      it "returns all stories" do
        get stories_url, params: {}, headers: { "Turbo-Frame" => "stories_results" }
        expect(response.body).to include(published_story.title)
        expect(response.body).to include(public_story.title)
        expect(response.body).to include(private_story.title)
      end

      it "shows the windows audience as a locked admin-only chip" do
        published_story.update!(windows_type: create(:windows_type, short_name: "Combined Audience"))

        get stories_url, params: {}, headers: { "Turbo-Frame" => "stories_results" }

        tags = Capybara.string(response.body).find("tr", text: published_story.title).find("div.flex-wrap")
        expect(tags.first("*")).to have_text("Combined Audience")
        expect(tags.find("span.admin-only", text: "Combined Audience")).to have_css("i.fa-lock")
      end

      it "shows unpublished tags" do
        published_story.sectorable_items.create!(sector: create(:sector, :unpublished, name: "Hidden Sector"))

        get stories_url, params: {}, headers: { "Turbo-Frame" => "stories_results" }

        expect(Capybara.string(response.body)).to have_link("Hidden Sector")
      end

      it "shows funder-only stories to admins, flagged with a chip" do
        get stories_url, params: {}, headers: { "Turbo-Frame" => "stories_results" }
        expect(response.body).to include(funder_only_story.title)
        expect(response.body).to include("Funder-only")
      end

      it "narrows to funder-only stories when the funder_only filter is set" do
        get stories_url(funder_only: "true"), headers: { "Turbo-Frame" => "stories_results" }
        expect(response.body).to include(funder_only_story.title)
        expect(response.body).not_to include(published_story.title)
      end

      it "filters by organization_id on lazy turbo-frame request" do
        other_org = create(:organization)
        story_in_other_org = Story.create!(base_attributes.merge(
          title: "Other Org Story #{SecureRandom.hex(4)}",
          organization_id: other_org.id,
          published: true
        ))

        get stories_url(organization_id: organization.id), headers: { "Turbo-Frame" => "stories_results" }
        expect(response.body).to include(published_story.title)
        expect(response.body).not_to include(story_in_other_org.title)
      end

      it "links each row's organization and workshop out of the results frame" do
        orgless = create(:story, :published, organization: nil, title: "Orgless Story")
        get stories_url, params: {}, headers: { "Turbo-Frame" => "stories_results" }

        page = Capybara.string(response.body)
        expect(response).to have_http_status(:ok)
        expect(page).to have_css("a[href='#{organization_path(organization)}'][data-turbo-frame='_top']", text: organization.name)
        expect(page).to have_css("a[href='#{workshop_path(workshop)}'][data-turbo-frame='_top']", text: workshop.title)
        expect(page).to have_text(orgless.title)
      end

      it "shows an external workshop title in both the link and its hover text" do
        story = create(:story, :published, workshop: nil, title: "Variant Story")
        story.story_workshops.create!(workshop: workshop, external_workshop_title: "Teen variant")

        get stories_url(title: "Variant Story"), headers: { "Turbo-Frame" => "stories_results" }

        page = Capybara.string(response.body)
        expect(page).to have_css("div[title='Teen variant'] a[href='#{workshop_path(workshop)}']", text: "Teen variant")
      end

      it "marks a video story's still with a play icon" do
        Story.create!(base_attributes.merge(title: "Video Story", youtube_url: "https://www.youtube.com/watch?v=abc123", published: true))

        get stories_url(title: "Video Story"), headers: { "Turbo-Frame" => "stories_results" }

        expect(Capybara.string(response.body)).to have_css("tbody .fa-play")
      end

      it "leaves a non-video story's still unmarked" do
        get stories_url(title: published_story.title), headers: { "Turbo-Frame" => "stories_results" }

        expect(Capybara.string(response.body)).to have_no_css("tbody .fa-play")
      end

      it "shows the empty-state message when no stories match" do
        get stories_url(title: "no-such-story-zzz"), headers: { "Turbo-Frame" => "stories_results" }
        expect(response.body).to include("No stories found")
      end

      it "finds stories by organization name in the keyword search" do
        other_org = create(:organization, name: "Riverbend Shelter")
        Story.create!(base_attributes.merge(title: "Shelter mural story", organization_id: other_org.id, published: true))

        get stories_url(query: "riverbend"), headers: { "Turbo-Frame" => "stories_results" }
        expect(response.body).to include("Shelter mural story")
        expect(response.body).not_to include(published_story.title)
      end

      it "filters to publicly featured stories in the chosen sector" do
        education = create(:sector, :published, name: "Education")
        featured_story = create(:story, :published, :publicly_visible, :publicly_featured, title: "Featured education story")
        featured_story.sectorable_items.create!(sector: education, is_primary: true)
        plain_story = create(:story, :published, :publicly_visible, title: "Plain education story")
        plain_story.sectorable_items.create!(sector: education, is_primary: true)

        get stories_url(sector_ids: [ education.id ], publicly_featured: "1"), headers: { "Turbo-Frame" => "stories_results" }

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Featured education story")
        expect(response.body).not_to include("Plain education story", published_story.title)
      end

      it "filters by a picked author or organization" do
        author = create(:person)
        authored = create(:story, :published, title: "Authored story", author: author)
        co_authored = create(:story, :published, title: "Co-authored story", author: create(:person), co_author: author)
        org_story = create(:story, :published, title: "Org story", organization: organization)

        get stories_url(author_or_organization_sgid: author.to_sgid.to_s), headers: { "Turbo-Frame" => "stories_results" }
        expect(response.body).to include(authored.title, co_authored.title)
        expect(response.body).not_to include(org_story.title)

        get stories_url(author_or_organization_sgid: organization.to_sgid.to_s), headers: { "Turbo-Frame" => "stories_results" }
        expect(response.body).to include(org_story.title, published_story.title)
        expect(response.body).not_to include(authored.title)
      end

      it "combines author and organization into one picker" do
        get stories_url(author_or_organization_sgid: organization.to_sgid.to_s)

        page = Capybara.string(response.body)
        expect(page).to have_select("author_or_organization_sgid", selected: "#{organization.name} · Organization")
        expect(page).to have_no_field("author_name")
        expect(page).to have_no_select("organization_id")
      end

      it "offers unpublished sectors in the sector filter, flagged admin-only" do
        create(:sector, :published, name: "Education")
        create(:sector, :unpublished, name: "Retired Sector")

        get stories_url

        page = Capybara.string(response.body)
        expect(page).to have_select("sector_ids", with_options: [ "Education", "Retired Sector" ])
        expect(page).to have_css("option[data-admin-only='true']", text: "Retired Sector")
        expect(page).to have_no_css("option[data-admin-only]", text: "Education")
      end

      it "finds stories by sector, age range, and story population tag names in the keyword search" do
        sector_story = Story.create!(base_attributes.merge(title: "Sector tagged story", published: true))
        sector_story.sectorable_items.create!(sector: create(:sector, :published, name: "Military/Veterans"))
        age_story = Story.create!(base_attributes.merge(title: "Age range tagged story", published: true))
        age_story.categorizable_items.create!(category: create(:category, :published, name: "Teens",
                                                                category_type: create(:category_type, name: AgeGroupTaggable::AGE_RANGE_CATEGORY_TYPE)))
        population_story = Story.create!(base_attributes.merge(title: "Population tagged story", published: true))
        population_story.categorizable_items.create!(category: create(:category, :published, name: "Foster youth",
                                                                       category_type: create(:category_type, name: CategoriesTaggable::STORY_POPULATION_CATEGORY_TYPE)))

        get stories_url(query: "veterans"), headers: { "Turbo-Frame" => "stories_results" }
        expect(response.body).to include("Sector tagged story")
        expect(response.body).not_to include("Age range tagged story")

        get stories_url(query: "teens"), headers: { "Turbo-Frame" => "stories_results" }
        expect(response.body).to include("Age range tagged story")

        get stories_url(query: "foster"), headers: { "Turbo-Frame" => "stories_results" }
        expect(response.body).to include("Population tagged story")
      end

      it "filters by title and body query together" do
        match = Story.create!(base_attributes.merge(title: "Best Story Match", rhino_body: "healing through art", published: true))
        title_only = Story.create!(base_attributes.merge(title: "Best Story Other", rhino_body: "something else", published: true))
        body_only = Story.create!(base_attributes.merge(title: "Unrelated Tale", rhino_body: "healing through art", published: true))

        get stories_url(title: "Best Story", query: "healing"), headers: { "Turbo-Frame" => "stories_results" }

        expect(response.body).to include(match.title)
        expect(response.body).not_to include(title_only.title)
        expect(response.body).not_to include(body_only.title)
      end

      describe "external link handling" do
        let(:turbo_headers) { { "Turbo-Frame" => "stories_results" } }

        let!(:external_story) do
          create(:story, :published, title: "External Story", website_url: "https://example.com/article")
        end

        let!(:internal_story) do
          create(:story, :published, title: "Internal Story", website_url: nil)
        end

        it "View button links to external URL for stories with website_url" do
          get stories_url, params: {}, headers: turbo_headers
          expect(response.body).to include('href="https://example.com/article"')
        end

        it "View button links to show page for stories without website_url" do
          get stories_url, params: {}, headers: turbo_headers
          expect(response.body).to include(%(href="#{story_path(internal_story)}"))
        end

        it "shows admin-only Details button for stories with external URL" do
          get stories_url, params: {}, headers: turbo_headers
          expect(response.body).to include(%(href="#{story_path(external_story, no_redirect: true)}"))
          expect(response.body).to include("Details")
        end

        it "does not show Details button for stories without external URL" do
          get stories_url, params: {}, headers: turbo_headers
          expect(response.body).not_to include(%(href="#{story_path(internal_story, no_redirect: true)}"))
        end
      end

      describe "sorting" do
        let(:turbo_headers) { { "Turbo-Frame" => "stories_results" } }

        let(:org_alpha) { create(:organization, name: "Alpha Org") }
        let(:org_zulu) { create(:organization, name: "Zulu Org") }
        let(:wt_adult) { create(:windows_type, short_name: "Adult") }
        let(:wt_children) { create(:windows_type, short_name: "Children") }
        let(:ws_art) { create(:workshop, title: "Art Workshop") }
        let(:ws_music) { create(:workshop, title: "Music Workshop") }

        let(:author_alice) do
          person = create(:person, first_name: "Alice", last_name: "Smith")
          person.user
        end
        let(:author_zara) do
          person = create(:person, first_name: "Zara", last_name: "Jones")
          person.user
        end

        let!(:story_a) do
          create(:story, :published,
            title: "Alpha Story",
            windows_type: wt_adult,
            workshop: ws_art,
            organization: org_alpha,
            created_by: author_alice).tap do |s|
            s.update_columns(created_at: 3.days.ago, updated_at: 1.day.ago)
          end
        end

        let!(:story_z) do
          create(:story, :published,
            title: "Zulu Story",
            windows_type: wt_children,
            workshop: ws_music,
            organization: org_zulu,
            created_by: author_zara).tap do |s|
            s.update_columns(created_at: 1.day.ago, updated_at: 3.days.ago)
          end
        end

        def titles_in_response
          response.body.scan(/(?:Alpha|Zulu) Story/)
        end

        it "defaults to created_at desc when no sort param" do
          get stories_url, params: {}, headers: turbo_headers
          expect(titles_in_response).to eq([ "Zulu Story", "Alpha Story" ])
        end

        it "sorts by title asc" do
          get stories_url, params: { sort: "title", direction: "asc" }, headers: turbo_headers
          expect(titles_in_response).to eq([ "Alpha Story", "Zulu Story" ])
        end

        it "sorts by title desc" do
          get stories_url, params: { sort: "title", direction: "desc" }, headers: turbo_headers
          expect(titles_in_response).to eq([ "Zulu Story", "Alpha Story" ])
        end

        it "sorts by updated_at asc" do
          get stories_url, params: { sort: "updated_at", direction: "asc" }, headers: turbo_headers
          expect(titles_in_response).to eq([ "Zulu Story", "Alpha Story" ])
        end

        describe "by tags" do
          let(:audience_type) { create(:category_type, name: "StoryPopulation") }

          def tag_primary(story, sector_name:, audience_name:)
            story.sectorable_items.create!(sector: create(:sector, :published, name: sector_name), is_primary: true)
            story.categorizable_items.create!(category: create(:category, :published, name: audience_name, category_type: audience_type), is_primary: true)
          end

          it "sorts by primary sector" do
            tag_primary(story_a, sector_name: "Veterans", audience_name: "Self")
            tag_primary(story_z, sector_name: "Arts", audience_name: "Teens")

            get stories_url, params: { sort: "tags", direction: "asc" }, headers: turbo_headers
            expect(titles_in_response).to eq([ "Zulu Story", "Alpha Story" ])
          end

          it "breaks a primary sector tie on primary audience" do
            shared_sector = create(:sector, :published, name: "Shared")
            story_a.sectorable_items.create!(sector: shared_sector, is_primary: true)
            story_z.sectorable_items.create!(sector: shared_sector, is_primary: true)
            story_a.categorizable_items.create!(category: create(:category, :published, name: "Teens", category_type: audience_type), is_primary: true)
            story_z.categorizable_items.create!(category: create(:category, :published, name: "Colleagues", category_type: audience_type), is_primary: true)

            get stories_url, params: { sort: "tags", direction: "asc" }, headers: turbo_headers
            expect(titles_in_response).to eq([ "Zulu Story", "Alpha Story" ])
          end
        end

        it "sorts by workshop asc" do
          get stories_url, params: { sort: "workshop", direction: "asc" }, headers: turbo_headers
          expect(titles_in_response).to eq([ "Alpha Story", "Zulu Story" ])
        end

        it "sorts by workshop using a link's typed-in title when it has no workshop" do
          [ story_a, story_z ].each { |story| story.story_workshops.destroy_all }
          story_a.story_workshops.create!(external_workshop_title: "Zeppelin Session")
          story_z.story_workshops.create!(external_workshop_title: "Aardvark Session")

          get stories_url, params: { sort: "workshop", direction: "asc" }, headers: turbo_headers
          expect(titles_in_response).to eq([ "Zulu Story", "Alpha Story" ])
        end

        it "sorts by author asc" do
          get stories_url, params: { sort: "author", direction: "asc" }, headers: turbo_headers
          expect(titles_in_response).to eq([ "Alpha Story", "Zulu Story" ])
        end

        it "sorts by the credited author, not the creator, when they differ" do
          # Explicit authors invert the creators: story_a is created by Alice but
          # authored by Zeke; story_z is created by Zara but authored by Aaron.
          # The column shows the author, so the sort must key off it too — keying
          # off the creator would put Alpha before Zulu.
          story_a.update!(author: create(:person, first_name: "Zeke", last_name: "Zimmer"))
          story_z.update!(author: create(:person, first_name: "Aaron", last_name: "Adams"))

          get stories_url, params: { sort: "author", direction: "asc" }, headers: turbo_headers
          expect(titles_in_response).to eq([ "Zulu Story", "Alpha Story" ])
        end

        it "sorts by organization asc" do
          get stories_url, params: { sort: "organization", direction: "asc" }, headers: turbo_headers
          expect(titles_in_response).to eq([ "Alpha Story", "Zulu Story" ])
        end

        it "falls back to created_at desc for invalid sort column" do
          get stories_url, params: { sort: "bogus" }, headers: turbo_headers
          expect(titles_in_response).to eq([ "Zulu Story", "Alpha Story" ])
        end

        it "combines sort with title filter" do
          get stories_url, params: { sort: "title", direction: "desc", title: "Story" }, headers: turbo_headers
          expect(titles_in_response).to eq([ "Zulu Story", "Alpha Story" ])
        end
      end
    end

    describe "GET /show" do
      it "can view any story" do
        get story_url(private_story)
        expect(response).to have_http_status(:ok)
      end

      it "redirects to the website_url when the story has an external link" do
        private_story.update!(website_url: "https://example.com/article")

        get story_url(private_story)

        expect(response).to have_http_status(:found)
        expect(response).to redirect_to("https://example.com/article")
      end

      it "renders the story instead of redirecting when no_redirect is set" do
        private_story.update!(website_url: "https://example.com/article")

        get story_url(private_story, no_redirect: true)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(private_story.title)
      end

      it "renders the story when website_url isn't a valid external link" do
        private_story.update!(website_url: "AWBW newsletter")

        get story_url(private_story)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(private_story.title)
      end

      it "leads the image carousel with the story's video" do
        private_story.update!(youtube_url: "https://youtu.be/abc123")
        create(:primary_asset, owner: private_story).file.attach(io: StringIO.new("image"), filename: "art.png", content_type: "image/png")

        get story_url(private_story)

        slides = Capybara.string(response.body).all("#hero-image .swiper-slide")
        expect(slides.size).to eq(2)
        expect(slides.first).to have_css("iframe[src='https://www.youtube.com/embed/abc123?enablejsapi=1']")
      end
    end

    describe "GET /edit" do
      it "renders the hover definitions panel with copy for each flag" do
        get edit_story_url(private_story)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("group-hover:block")
        expect(response.body).to include(VisibilityFlagsHelper::FLAG_DEFINITIONS[:publicly_visible][:description])
      end

      it "tells the editor which image shape looks best" do
        get edit_story_url(private_story)

        expect(response.body).to include(CGI.escapeHTML(StorySharesHelper::STORY_IMAGE_GUIDANCE))
      end
    end

    describe "POST /create" do
      it "creates a story" do
        expect {
          post stories_url, params: { story: base_attributes }
        }.to change(Story, :count).by(1)

        expect(response).to redirect_to(story_url(Story.last, no_redirect: true))
      end

      it "redirects with 303 See Other so Turbo advances past the form" do
        post stories_url, params: { story: base_attributes }
        expect(response).to have_http_status(:see_other)
      end

      it "records the current user as created_by regardless of submitted value" do
        someone_else = create(:user)
        post stories_url, params: { story: base_attributes.merge(created_by_id: someone_else.id) }

        expect(Story.last.created_by).to eq(admin)
      end

      it "assigns the chosen person as author" do
        facilitator = create(:person)
        post stories_url, params: { story: base_attributes.merge(author_id: facilitator.id) }

        expect(Story.last.author).to eq(facilitator)
      end

      it "assigns a second author alongside the first" do
        author = create(:person)
        co_author = create(:person)
        post stories_url, params: { story: base_attributes.merge(author_id: author.id, co_author_id: co_author.id) }

        story = Story.last
        expect(story.author).to eq(author)
        expect(story.co_author).to eq(co_author)
      end

      context "when promoting a story idea into a story" do
        let(:submitter) { create(:user, email: "submitter@example.com") }
        let(:story_idea) { create(:story_idea, created_by: submitter) }
        let(:author) { create(:person, email: "author@example.com") }

        it "holds both promotion notices while the story is unpublished" do
          expect {
            post stories_url, params: { story: base_attributes.merge(story_idea_id: story_idea.id) }
          }.not_to change(Notification, :count)
        end

        it "notifies the story's author, not the idea's submitter, and an admin when created already published" do
          expect {
            post stories_url, params: { story: base_attributes.merge(story_idea_id: story_idea.id, author_id: author.id, published: "1") }
          }.to change(Notification, :count).by(2)

          person_note = Notification.find_by(kind: "story_promoted")
          expect(person_note.recipient_role).to eq("person")
          expect(person_note.recipient_email).to eq("author@example.com")
          expect(person_note.person).to eq(author)
          expect(person_note.noticeable).to eq(Story.last)

          admin_note = Notification.find_by(kind: "story_promoted_fyi")
          expect(admin_note.recipient_role).to eq("admin")
          expect(admin_note.recipient_email).to eq(EmailConfigHelpers::PROGRAMS_EMAIL)
        end

        it "sends the author the shared-with-funder email when a funder-only story is published" do
          post stories_url, params: { story: base_attributes.merge(story_idea_id: story_idea.id, author_id: author.id, published: "1", funder_only: "1") }

          expect(Notification.where(noticeable: Story.last).pluck(:kind, :recipient_email)).to contain_exactly(
            [ "story_shared_with_funder", "author@example.com" ],
            [ "story_promoted_fyi", Setting.programs_email ]
          )
        end

        it "pre-checks the funder-only box when promoting a funder-only idea" do
          funder_idea = create(:story_idea, :funder_only, created_by: submitter)
          get new_story_url(story_idea_id: funder_idea.id)

          checkbox = Nokogiri::HTML(response.body).at_css("input#story_funder_only[type='checkbox']")
          expect(checkbox["checked"]).to be_present
        end

        it "opens the form for an idea filed without an organization" do
          get new_story_url(story_idea_id: create(:story_idea, organization: nil).id)

          expect(response).to have_http_status(:ok)
        end

        it "leaves the funder-only box unchecked when promoting a regular idea" do
          get new_story_url(story_idea_id: story_idea.id)

          checkbox = Nokogiri::HTML(response.body).at_css("input#story_funder_only[type='checkbox']")
          expect(checkbox["checked"]).to be_nil
        end
      end

      it "persists funder_only when the box is checked on submit" do
        post stories_url, params: { story: base_attributes.merge(funder_only: "1") }
        expect(Story.order(:created_at).last).to be_funder_only
      end

      it "sends nothing for an unpublished story with no story idea" do
        expect {
          post stories_url, params: { story: base_attributes.merge(author_id: create(:person).id) }
        }.not_to change(Notification, :count)
      end

      it "emails the authors and an admin when a story with no story idea is created published" do
        author = create(:person, email: "author@example.com")
        co_author = create(:person, email: "co-author@example.com")
        post stories_url, params: { story: base_attributes.merge(author_id: author.id, co_author_id: co_author.id, published: "1") }

        expect(Notification.where(noticeable: Story.last).pluck(:kind, :recipient_email, :person_id)).to contain_exactly(
          [ "story_promoted", "author@example.com", author.id ],
          [ "story_promoted", "co-author@example.com", co_author.id ],
          [ "story_promoted_fyi", Setting.programs_email, nil ]
        )
      end

      it "sends the authors the shared-with-funder email for a funder-only story" do
        author = create(:person, email: "author@example.com")
        post stories_url, params: { story: base_attributes.merge(author_id: author.id, published: "1", funder_only: "1") }

        expect(Notification.where(noticeable: Story.last).pluck(:kind, :recipient_email)).to contain_exactly(
          [ "story_shared_with_funder", "author@example.com" ],
          [ "story_promoted_fyi", Setting.programs_email ]
        )
      end
    end

    describe "GET /new from a workshop page" do
      it "pre-selects the workshop passed in the workshop_id param" do
        workshop = create(:workshop, title: "Origin Workshop")

        get new_story_url(workshop_id: workshop.id)

        expect(response).to have_http_status(:ok)
        selected = Nokogiri::HTML(response.body)
          .at("select[name='story[story_workshops_attributes][0][workshop_id]'] option[selected]")
        expect(selected&.[]("value")).to eq(workshop.id.to_s)
      end

      it "offers a back link to the originating workshop" do
        workshop = create(:workshop)

        get new_story_url(workshop_id: workshop.id, return_to: "workshop")

        expect(response.body).to include(workshop_path(workshop, anchor: "workshopStories"))
      end

      it "keeps the back link after a rejected save" do
        workshop = create(:workshop)

        post stories_url, params: { return_to: "workshop", workshop_id: workshop.id,
                                    story: { title: "" } }

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.body).to include(workshop_path(workshop, anchor: "workshopStories"))
      end

      it "pre-selects the windows audience passed in the windows_type_id param" do
        workshop = create(:workshop)

        get new_story_url(workshop_id: workshop.id, windows_type_id: workshop.windows_type_id)

        expect(response).to have_http_status(:ok)
        selected = Nokogiri::HTML(response.body)
          .at("select[name='story[windows_type_id]'] option[selected]")
        expect(selected&.[]("value")).to eq(workshop.windows_type_id.to_s)
      end
    end

    describe "GET /new promoting from a story idea" do
      it "copies the idea's workshop and external title into the new story form" do
        workshop = create(:workshop, title: "Promoted Workshop")
        idea = create(:story_idea, workshop: workshop, external_workshop_title: "Unlisted Session")

        get new_story_url(story_idea_id: idea.id)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Promoted Workshop")
        expect(response.body).to include("Unlisted Session")
      end

      it "carries the idea's author, second author, and spotlighted facilitator into the new story form" do
        first = create(:person, first_name: "Ada", last_name: "Lovelace")
        second = create(:person, first_name: "Grace", last_name: "Hopper")
        spotlight = create(:person, first_name: "Katherine", last_name: "Johnson")
        idea = create(:story_idea, author: first, co_author: second,
                                   co_author_credit_preference: "first_name_only",
                                   spotlighted_facilitator: spotlight)

        get new_story_url(story_idea_id: idea.id)

        expect(response).to have_http_status(:ok)
        page = Capybara.string(response.body)
        expect(page).to have_select("story[author_id]", selected: first.remote_search_label[:label])
        expect(page).to have_select("story[co_author_id]", selected: second.remote_search_label[:label])
        expect(page).to have_select("story[spotlighted_facilitator_id]", selected: spotlight.remote_search_label[:label])
        expect(page).to have_select("story[co_author_credit_preference]", selected: "First name only")
      end
    end

    describe "PATCH /update linked workshops" do
      let(:workshop) { create(:workshop, title: "Anger Volcano") }

      it "accepts removing a workshop row and re-adding the same workshop" do
        story = create(:story, :published, workshop: nil)
        existing = story.story_workshops.create!(workshop: workshop)

        patch story_url(story), params: { story: { story_workshops_attributes: {
          "0" => { id: existing.id, workshop_id: workshop.id, _destroy: "1" },
          "1" => { workshop_id: workshop.id, external_workshop_title: "Retyped" }
        } } }

        expect(response).to have_http_status(:see_other)
        row = story.reload.story_workshops.sole
        expect(row.workshop).to eq(workshop)
        expect(row.external_workshop_title).to eq("Retyped")
      end

      it "reports an error when a new story is created with the same workshop twice" do
        expect {
          post stories_url, params: { story: base_attributes.except(:workshop_id).merge(
            story_workshops_attributes: {
              "0" => { workshop_id: workshop.id },
              "1" => { workshop_id: workshop.id }
            }
          ) }
        }.not_to change(Story, :count)

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.body).to include("is already linked to this story")
      end

      it "reports an error when the same workshop is added twice" do
        story = create(:story, :published, workshop: nil)

        patch story_url(story), params: { story: { story_workshops_attributes: {
          "0" => { workshop_id: workshop.id },
          "1" => { workshop_id: workshop.id }
        } } }

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.body).to include("is already linked to this story")
        expect(story.reload.story_workshops).to be_empty
      end

      it "accepts the same workshop twice under different titles" do
        story = create(:story, :published, workshop: nil)

        patch story_url(story), params: { story: { story_workshops_attributes: {
          "0" => { workshop_id: workshop.id },
          "1" => { workshop_id: workshop.id, external_workshop_title: "Teen variant" }
        } } }

        expect(response).to have_http_status(:see_other)
        expect(story.reload.story_workshops.count).to eq(2)
      end
    end

    describe "PATCH /update publishing a promoted story" do
      let(:submitter) { create(:user, :with_person, email: "submitter@example.com") }
      let(:story_idea) { create(:story_idea, created_by: submitter) }
      let(:promoted_story) { Story.create!(base_attributes.merge(story_idea: story_idea, author: submitter.person, published: false)) }

      def promotion_notices
        Notification.where(noticeable: promoted_story).pluck(:kind, :recipient_email)
      end

      it "notifies the story's author and an admin when the story is published" do
        patch story_url(promoted_story), params: { story: { published: "1" } }

        expect(promotion_notices).to contain_exactly(
          [ "story_promoted", submitter.email ],
          [ "story_promoted_fyi", Setting.programs_email ]
        )
      end

      it "sends nothing while the story stays unpublished" do
        patch story_url(promoted_story), params: { story: { title: "Retitled" } }

        expect(promotion_notices).to be_empty
      end

      it "does not resend either notice when the story is unpublished and republished" do
        patch story_url(promoted_story), params: { story: { published: "1" } }
        patch story_url(promoted_story), params: { story: { published: "0" } }
        patch story_url(promoted_story), params: { story: { published: "1" } }

        expect(promotion_notices.size).to eq(2)
      end

      it "emails the author and an admin when publishing a story with no story idea" do
        author = create(:person, email: "author@example.com")
        private_story.update!(author: author)

        patch story_url(private_story), params: { story: { published: "1" } }

        expect(Notification.where(noticeable: private_story).pluck(:kind, :recipient_email)).to contain_exactly(
          [ "story_promoted", "author@example.com" ],
          [ "story_promoted_fyi", Setting.programs_email ]
        )
      end

      it "sends only the admin FYI when publishing a story with no story idea or author" do
        patch story_url(private_story), params: { story: { published: "1" } }

        expect(Notification.where(noticeable: private_story).pluck(:kind)).to contain_exactly("story_promoted_fyi")
      end
    end

    describe "primary sector and category" do
      let(:health) { create(:sector, :published, name: "Healthcare") }
      let(:education) { create(:sector, :published, name: "Education") }
      let(:population) { create(:category_type, :published, name: CategoriesTaggable::STORY_POPULATION_CATEGORY_TYPE, story_specific: true) }
      let(:children) { create(:category, :published, name: "Children", category_type: population) }
      let(:teens) { create(:category, :published, name: "Teens", category_type: population) }

      it "marks the starred sector and category primary on create" do
        post stories_url, params: { story: base_attributes.merge(
          sector_ids: [ health.id, education.id ], primary_sector_id: education.id,
          category_ids: [ children.id, teens.id ], primary_category_id: teens.id
        ) }

        story = Story.order(:created_at).last
        expect(story.primary_sector).to eq(education)
        expect(story.sectorable_items.where(is_primary: true).count).to eq(1)
        expect(story.primary_category).to eq(teens)
        expect(story.categorizable_items.where(is_primary: true).count).to eq(1)
      end

      it "tags a starred sector and category even when their boxes are unchecked" do
        post stories_url, params: { story: base_attributes.merge(
          sector_ids: [ "" ], primary_sector_id: health.id,
          category_ids: [ "" ], primary_category_id: children.id
        ) }

        story = Story.order(:created_at).last
        expect(story.sectors).to contain_exactly(health)
        expect(story.primary_sector).to eq(health)
        expect(story.primary_category).to eq(children)
      end

      it "moves the primary on update and clears it when unstarred" do
        story = create(:story, :published)
        story.sectorable_items.create!(sector: health, is_primary: true)
        story.sectorable_items.create!(sector: education, is_primary: false)
        story.categorizable_items.create!(category: children, is_primary: true)

        patch story_url(story), params: { story: {
          sector_ids: [ health.id, education.id ], primary_sector_id: education.id,
          category_ids: [ children.id ], primary_category_id: ""
        } }

        expect(response).to have_http_status(:see_other)
        expect(story.reload.primary_sector).to eq(education)
        expect(story.sectorable_items.where(is_primary: true).count).to eq(1)
        expect(story.primary_category).to be_nil
        expect(story.categories).to contain_exactly(children)
      end

      it "marks a starred age range primary" do
        elders = create(:category, :published, name: "Elders", category_type: create(:category_type, :published, name: "AgeRange"))

        post stories_url, params: { story: base_attributes.merge(
          category_ids: [ elders.id ], primary_category_id: elders.id
        ) }

        expect(Story.order(:created_at).last.primary_category).to eq(elders)
      end

      it "ignores a primary category outside the audience types" do
        theme = create(:category, :published)

        post stories_url, params: { story: base_attributes.merge(
          category_ids: [ theme.id ], primary_category_id: theme.id
        ) }

        story = Story.order(:created_at).last
        expect(story.categories).to contain_exactly(theme)
        expect(story.primary_category).to be_nil
      end

      it "only offers the category star on the audience tag set" do
        children
        theme = create(:category, :published, category_type: create(:category_type, :published))

        get edit_story_url(create(:story, :published))

        page = Nokogiri::HTML(response.body)
        expect(page.at_css("input#story_primary_category_id_#{children.id}")).to be_present
        expect(page.at_css("input#story_category_ids_#{theme.id}")).to be_present
        expect(page.at_css("input#story_primary_category_id_#{theme.id}")).to be_nil
      end

      it "shows published age ranges, then published story populations, as one starrable tag set" do
        age_range = create(:category_type, :published, name: "AgeRange")
        elders = create(:category, :published, name: "Elders", category_type: age_range)
        create(:category, name: "Infants", category_type: age_range)
        self_category = create(:category, :published, name: "Self", category_type: population)
        create(:category, name: "Teens_", category_type: population)

        get edit_story_url(create(:story, :published))

        page = Nokogiri::HTML(response.body)
        grid = page.at_css("[data-controller='primary-tag']:has(#story_primary_category_id_#{elders.id})")
        rows = grid.css("> div").map { |row| row.css("span.text-sm").map { |label| label.text.strip } }
        expect(rows).to eq([ [ "Elders" ], [ "Self" ] ])
        expect(page.css("#story_category_ids_#{self_category.id}").size).to eq(1)
      end

      it "leaves existing primaries alone when the form doesn't send a primary" do
        story = create(:story, :published)
        story.sectorable_items.create!(sector: health, is_primary: true)

        patch story_url(story), params: { story: { sector_ids: [ health.id ] } }

        expect(story.reload.primary_sector).to eq(health)
      end

      it "shows the starred primary sector on the story page" do
        story = create(:story, :published)
        story.sectorable_items.create!(sector: health, is_primary: true)

        get story_url(story, no_redirect: true)

        expect(Capybara.string(response.body)).to have_css("a[title='Primary sector'] i.fa-star")
      end

      it "stars the current primaries on the edit form" do
        story = create(:story, :published)
        story.sectorable_items.create!(sector: health, is_primary: true)
        story.categorizable_items.create!(category: children, is_primary: true)

        get edit_story_url(story)

        page = Nokogiri::HTML(response.body)
        expect(page.at_css("input#story_primary_sector_id_#{health.id}")["checked"]).to be_present
        expect(page.at_css("input#story_primary_category_id_#{children.id}")["checked"]).to be_present
      end

      it "carries the story idea's primaries into the promotion form" do
        story_idea = create(:story_idea)
        story_idea.sectorable_items.create!(sector: health, is_primary: true)
        story_idea.categorizable_items.create!(category: children, is_primary: true)

        get new_story_url(story_idea_id: story_idea.id)

        page = Nokogiri::HTML(response.body)
        expect(page.at_css("input#story_primary_sector_id_#{health.id}")["checked"]).to be_present
        expect(page.at_css("input#story_primary_category_id_#{children.id}")["checked"]).to be_present
      end
    end

    describe "comments and communications on the edit page" do
      it "renders the combined comments and communications section" do
        get edit_story_url(published_story)
        expect(response.body).to include("Comments &amp; communications")
        expect(response.body).to include("Add comment")
        expect(response.body).to include("Add communication")
      end

      it "saves a new comment with its topic, authored by the current user" do
        expect {
          patch story_url(published_story),
                params: { story: { comments_attributes: { "0" => { topic: "Follow-up", body: "Emailed the facilitator" } } } }
        }.to change { published_story.comments.count }.by(1)

        comment = published_story.comments.order(:created_at).last
        expect(comment.body).to eq("Emailed the facilitator")
        expect(comment.topic).to eq("Follow-up")
        expect(comment.created_by).to eq(admin)
      end

      it "logs a communication against the story" do
        expect {
          patch story_url(published_story),
                params: { story: { notifications_attributes: { "0" => { email_subject: "Called the facilitator" } } } }
        }.to change { published_story.notifications.count }.by(1)

        note = published_story.notifications.last
        expect(note.noticeable).to eq(published_story)
        expect(note.email_subject).to eq("Called the facilitator")
        expect(note.recipient_email).to eq(published_story.communications_email.presence || "n/a")
      end
    end
  end

  # ==========================================================
  # REGULAR USER (authenticated, not admin)
  # ==========================================================
  describe "as a facilitator" do
    let(:facilitator) { create(:user, :facilitator, :member) }
    let(:author) { create(:person) }

    before { sign_in facilitator }

    it "offers the author or organization picker while profiles are open" do
      get stories_url

      page = Capybara.string(response.body)
      expect(page).to have_select("author_or_organization_sgid")
      expect(page).to have_no_field("author_name")
    end

    it "keeps the author name and organization fields in production" do
      allow(Rails.env).to receive(:production?).and_return(true)

      get stories_url

      page = Capybara.string(response.body)
      expect(page).to have_field("author_name")
      expect(page).to have_no_select("author_or_organization_sgid")
    end

    it "leaves out the picked author's anonymous credits" do
      create(:story, :published, title: "Openly credited story", author: author)
      create(:story, :published, title: "Anonymously credited story", author: author, author_credit_preference: "anonymous")

      get stories_url(author_or_organization_sgid: author.to_sgid.to_s), headers: { "Turbo-Frame" => "stories_results" }

      expect(response.body).to include("Openly credited story")
      expect(response.body).not_to include("Anonymously credited story")
    end
  end

  describe "as regular_user" do
    before { sign_in regular_user }

    describe "GET /index" do
      it "only shows published stories" do
        get stories_url, params: {}, headers: { "Turbo-Frame" => "stories_results" }

        expect(response.body).to include(published_story.title)
        expect(response.body).to include(public_story.title)
        expect(response.body).not_to include(private_story.title)
      end

      it "offers published sectors and the author name and organization fields" do
        create(:sector, :published, name: "Education")
        create(:sector, :unpublished, name: "Retired Sector")

        get stories_url

        page = Capybara.string(response.body)
        expect(page).to have_select("sector_ids", with_options: [ "Education" ])
        expect(page).to have_no_css("option", text: "Retired Sector")
        expect(page).to have_field("visibility_publicly_featured")
        expect(page).to have_field("author_name")
        expect(page).to have_select("organization_id")
        expect(page).to have_no_select("author_or_organization_sgid")
      end

      it "shows each group's primary as a chip and lists the rest under +N more" do
        audience_type = create(:category_type, name: "StoryPopulation")
        published_story.sectorable_items.create!(sector: create(:sector, :published, name: "Arts Sector"))
        published_story.sectorable_items.create!(sector: create(:sector, :published, name: "Veterans Sector"), is_primary: true)
        published_story.categorizable_items.create!(category: create(:category, :published, name: "Teens", category_type: audience_type), is_primary: true)
        published_story.categorizable_items.create!(category: create(:category, :published, name: "Colleagues", category_type: audience_type))

        get stories_url, params: {}, headers: { "Turbo-Frame" => "stories_results" }

        row = Capybara.string(response.body).find("tr", text: published_story.title)
        expect(row).to have_link("Veterans Sector", href: taggings_path(sector_names_all: "Veterans Sector"))
        expect(row).to have_link("Teens", href: taggings_path(category_names_all: "Teens"))
        expect(row).to have_text("+2 more")
        more_list = row.find("ul.list-disc")
        expect(more_list).to have_link("Arts Sector", href: taggings_path(sector_names_all: "Arts Sector"))
        expect(more_list).to have_link("Colleagues", href: taggings_path(category_names_all: "Colleagues"))
        expect(more_list).to have_no_text("Veterans Sector")
      end

      it "hides unpublished tags and the windows audience" do
        published_story.update!(windows_type: create(:windows_type, short_name: "Combined Audience"))
        published_story.sectorable_items.create!(sector: create(:sector, :unpublished, name: "Hidden Sector"))

        get stories_url, params: {}, headers: { "Turbo-Frame" => "stories_results" }

        expect(response.body).not_to include("Hidden Sector")
        expect(response.body).not_to include("Combined Audience")
      end

      it "leaves a workshop the user can't view as plain text" do
        hidden_workshop = create(:workshop, :unpublished, title: "Draft Workshop")
        published_story.story_workshops.create!(workshop: hidden_workshop)

        get stories_url, params: {}, headers: { "Turbo-Frame" => "stories_results" }

        page = Capybara.string(response.body)
        expect(page).to have_text("Draft Workshop")
        expect(page).to have_no_link("Draft Workshop")
      end

      it "never shows funder-only stories" do
        get stories_url, params: {}, headers: { "Turbo-Frame" => "stories_results" }
        expect(response.body).not_to include(funder_only_story.title)
      end

      it "does not show Details button for external stories" do
        external_story = create(:story, :published, title: "External Story", website_url: "https://example.com")
        get stories_url, params: {}, headers: { "Turbo-Frame" => "stories_results" }
        expect(response.body).not_to include("Details")
        expect(response.body).to include('href="https://example.com"')
      end
    end

    describe "GET /show" do
      it "itemizes the author, co-author, and spotlighted facilitator" do
        author = create(:person, first_name: "Ada", last_name: "Author")
        co_author = create(:person, first_name: "Cole", last_name: "Coauthor")
        spotlight = create(:person, first_name: "Sky", last_name: "Spotlight")
        story = create(:story, :published, author:, co_author:, spotlighted_facilitator: spotlight,
                                           author_credit_preference: "full_name")

        get story_url(story)

        page = Capybara.string(response.body)
        expect(page).to have_text(story.credited_name_for_person(author))
        expect(page).to have_text(story.credited_name_for_person(co_author))
        expect(page).to have_text("Spotlighted facilitator: #{spotlight.name}")
      end

      it "links only the workshops and organization the user can open, showing a story's own workshop title" do
        open_workshop = create(:workshop, :published, title: "Open Workshop")
        draft_workshop = create(:workshop, :unpublished, title: "Draft Workshop")
        story = create(:story, :published, workshop: nil, organization: create(:organization, name: "Hidden Org"))
        story.story_workshops.create!(workshop: open_workshop, external_workshop_title: "Teen variant")
        story.story_workshops.create!(workshop: draft_workshop)
        story.story_workshops.create!(external_workshop_title: "Homegrown session")

        get story_url(story)

        page = Capybara.string(response.body)
        expect(page).to have_link("Teen variant", href: workshop_path(open_workshop))
        expect(page).to have_no_text("Open Workshop")
        expect(page).to have_text("Draft Workshop")
        expect(page).to have_no_link("Draft Workshop")
        expect(page).to have_text("Homegrown session")
        expect(page).to have_no_link("Homegrown session")
        expect(page).to have_text("Hidden Org")
        expect(page).to have_no_link("Hidden Org")
      end

      it "can view published story" do
        get story_url(published_story)
        expect(response).to have_http_status(:ok)
      end

      it "cannot view private story" do
        get story_url(private_story)
        expect(response).to redirect_to(root_path)
      end

      it "cannot view a funder-only story even though it is published and public" do
        get story_url(funder_only_story)
        expect(response).to redirect_to(root_path)
      end

      it "cannot view a funder-only story promoted from their idea when not credited as its author" do
        funder_only_story.update!(story_idea: create(:story_idea, :funder_only, created_by: regular_user))

        get story_url(funder_only_story)
        expect(response).to redirect_to(root_path)
      end
    end

    describe "POST /create" do
      it "is unauthorized" do
        post stories_url, params: { story: base_attributes }
        expect(response).to redirect_to(root_path)
      end
    end
  end

  # ==========================================================
  # GUEST (not authenticated)
  # ==========================================================
  describe "as guest" do
    describe "GET /index" do
      it "only shows publicly_visible stories" do
        get stories_url, params: {}, headers: { "Turbo-Frame" => "stories_results" }

        expect(response.body).to include(public_story.title)
        expect(response.body).not_to include(published_story.title)
        expect(response.body).not_to include(private_story.title)
        expect(response.body).not_to include(funder_only_story.title)
      end
    end

    describe "GET /show" do
      it "can view publicly visible story" do
        get story_url(public_story)
        expect(response).to have_http_status(:ok)
      end

      it "resolves a story by its slugged param" do
        get story_url(public_story)
        expect(public_story.to_param).to match(/\A\d+-/)
        expect(response).to have_http_status(:ok)
      end

      it "still resolves a story by its bare numeric id" do
        get story_url(id: public_story.id)
        expect(response).to have_http_status(:ok)
      end

      it "cannot view published-only story" do
        get story_url(published_story)
        expect(response).to redirect_to(root_path)
      end
    end

    describe "POST /create" do
      it "redirects to new user session path" do
        post stories_url, params: { story: base_attributes }
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end
end
