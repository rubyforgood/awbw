require "rails_helper"

RSpec.describe "/story_ideas", type: :request do
  include ActiveJob::TestHelper

  let(:windows_type) { create(:windows_type) }
  let(:workshop)     { create(:workshop) }
  let(:organization)      { create(:organization) }

  let(:regular_user) { create(:user, :member) }
  let(:admin)        { create(:user, :admin) }

  let(:valid_attributes) do
    {
      title: "The Future of Festivals",
      rhino_body: "<p>An exploration of how technology transforms community events.</p>",
      author_credit_preference: "full_name",
      permission_given: true,
      windows_type_id: windows_type.id,
      story_idea_workshops_attributes: [ { workshop_id: workshop.id } ],
      organization_id: organization.id,
      created_by_id: regular_user.id,
      updated_by_id: regular_user.id
    }
  end

  let(:invalid_attributes) do
    {
      title: nil,                   # title is required
      rhino_body: "",                     # body cannot be blank
      author_credit_preference: nil,     # missing preference
      created_by_id: nil            # missing creator
    }
  end

  context "as admin" do
    before { sign_in admin }

    describe "GET /index" do
      it "renders successfully" do
        get story_ideas_url
        expect(response).to be_successful
      end

      it "links each idea's workshop and organization, showing the idea's own workshop title" do
        org = create(:organization, name: "Index Org")
        story_idea = create(:story_idea, organization: org, workshop: nil)
        story_idea.story_idea_workshops.create!(workshop:, external_workshop_title: "Teen variant")

        get story_ideas_url

        page = Capybara.string(response.body)
        expect(page).to have_link("Teen variant", href: workshop_path(workshop))
        expect(page).to have_link("Index Org", href: organization_path(org))
        expect(response.body).not_to include("(from the")
      end

      it "filters story ideas by organization_id" do
        org = create(:organization)
        matching = create(:story_idea, organization: org)
        excluded = create(:story_idea)

        get story_ideas_url(organization_id: org.id)
        expect(response).to be_successful
        expect(response.body).to include(story_idea_path(matching))
        expect(response.body).not_to include(story_idea_path(excluded))
      end

      it "filters story ideas to the ones credited to a person, including ones staff entered for them" do
        author = create(:person)
        entered_for_them = create(:story_idea, created_by: create(:user), author:)
        excluded = create(:story_idea)

        get story_ideas_url(credited_person_id: author.id)

        expect(response.body).to include(story_idea_path(entered_for_them))
        expect(response.body).not_to include(story_idea_path(excluded))
      end

      it "sorts the whole list by a column header, not just the current page" do
        zebra = create(:story_idea, organization: create(:organization, name: "Zebra Arts"))
        alpha = create(:story_idea, organization: create(:organization, name: "Alpha Arts"))

        get story_ideas_url(sort: "organization", direction: "asc", number_of_items_per_page: 1)
        expect(response.body).to include(story_idea_path(alpha))
        expect(response.body).not_to include(story_idea_path(zebra))

        get story_ideas_url(sort: "organization", direction: "desc", number_of_items_per_page: 1)
        expect(response.body).to include(story_idea_path(zebra))
        expect(response.body).not_to include(story_idea_path(alpha))
      end

      it "renders every sortable column without error" do
        create(:story_idea)

        StoryIdeasController::SORTABLE_COLUMNS.each do |column|
          get story_ideas_url(sort: column, direction: "asc")
          expect(response).to be_successful
        end
      end

      it "shows a per-page dropdown that keeps the current filters and sort" do
        get story_ideas_url(query: "festival", sort: "name", direction: "asc", number_of_items_per_page: 50)

        page = Capybara.string(response.body)
        expect(page).to have_select("number_of_items_per_page", selected: "50")
        expect(page).to have_field("query", type: :hidden, with: "festival")
        expect(page).to have_field("sort", type: :hidden, with: "name")
      end
    end

    describe "GET /show" do
      it "renders successfully" do
        get story_idea_url(create(:story_idea))
        expect(response).to be_successful
      end

      it "renders the organization and author as links" do
        creator = create(:user)
        creator_person = create(:person, user: creator)
        org = create(:organization, name: "Community Arts Project")
        story_idea = create(:story_idea, created_by: creator, author: creator_person, organization: org)

        get story_idea_url(story_idea)

        page = Capybara.string(response.body)
        expect(page).to have_link(org.name, href: organization_path(org))
        expect(page).to have_link(creator.name, href: person_path(creator_person))
      end

      it "credits the story to its named authors, not the staff member who entered it" do
        submitter = create(:user, :with_person)
        author = create(:person, first_name: "Alexis", last_name: "Rosales", display_name_preference: "first_name_only")
        co_author = create(:person, first_name: "Jordan", last_name: "Lee")
        story_idea = create(:story_idea, created_by: submitter, author:, co_author:)

        get story_idea_url(story_idea)

        page = Capybara.string(response.body)
        authors = page.find(:xpath, "//div[span[normalize-space()='Authors:']]")
        expect(authors).to have_link("Alexis Rosales", href: person_path(author))
        expect(authors).to have_link("Jordan Lee", href: person_path(co_author))
        expect(authors).to have_no_text(submitter.person.full_name)
        author_credit = page.find(:xpath, "//div[span[normalize-space()='Author credit:']]")
        expect(author_credit).to have_text("Alexis and Jordan Lee")
      end

      it "credits nobody under Author when no author is named, not the submitter" do
        submitter = create(:user, :with_person)
        story_idea = create(:story_idea, created_by: submitter, author: nil)

        get story_idea_url(story_idea)

        authors = Capybara.string(response.body).find(:xpath, "//div[span[normalize-space()='Authors:']]")
        expect(authors).to have_text("—")
        expect(authors).to have_no_link(href: person_path(submitter.person))
      end

      it "shows a workshop reference's own title, linked to the workshop" do
        story_idea = create(:story_idea, workshop: nil)
        story_idea.story_idea_workshops.create!(workshop:, external_workshop_title: "Teen variant")
        story_idea.story_idea_workshops.create!(external_workshop_title: "Homegrown session")

        get story_idea_url(story_idea)

        page = Capybara.string(response.body)
        expect(page).to have_link("Teen variant", href: workshop_path(workshop))
        expect(page).to have_text("Homegrown session")
        expect(page).to have_no_link("Homegrown session")
        expect(response.body).not_to include("(from the")
      end

      it "stars the primary sector and category" do
        story_idea = create(:story_idea)
        story_idea.sectorable_items.create!(sector: create(:sector, :published), is_primary: true)
        population = create(:category_type, :published, name: CategoriesTaggable::STORY_POPULATION_CATEGORY_TYPE)
        story_idea.categorizable_items.create!(category: create(:category, :published, category_type: population), is_primary: true)

        get story_idea_url(story_idea)

        page = Capybara.string(response.body)
        expect(page).to have_css("i.fa-star[title='Primary sector']")
        expect(page).to have_css("i.fa-star[title='Primary category']")
      end
    end

    describe "GET /new" do
      it "renders successfully" do
        get new_story_idea_url
        expect(response).to be_successful
      end

      it "offers every organization, including ones the admin isn't affiliated with" do
        first_org = create(:organization, name: "First Arts Org")
        second_org = create(:organization, name: "Second Arts Org")

        get new_story_idea_url

        page = Capybara.string(response.body)
        option_values = page.all("select[name='story_idea[organization_id]'] option").map(&:value)
        expect(option_values).to include(first_org.id.to_s, second_org.id.to_s)
      end

      it "tells the submitter which image shape looks best" do
        get new_story_idea_url

        expect(response.body).to include(CGI.escapeHTML(StorySharesHelper::STORY_IMAGE_GUIDANCE))
      end
    end

    describe "POST /create with a primary sector and category" do
      let(:health) { create(:sector, :published, name: "Healthcare") }
      let(:education) { create(:sector, :published, name: "Education") }
      let(:population) { create(:category_type, :published, name: CategoriesTaggable::STORY_POPULATION_CATEGORY_TYPE) }
      let(:children) { create(:category, :published, name: "Children", category_type: population) }
      let(:teens) { create(:category, :published, name: "Teens", category_type: population) }

      it "marks the starred sector and category primary" do
        post story_ideas_url, params: { story_idea: valid_attributes.merge(
          sector_ids: [ health.id, education.id ], primary_sector_id: health.id,
          category_ids: [ children.id, teens.id ], primary_category_id: children.id
        ) }

        story_idea = StoryIdea.last
        expect(story_idea.primary_sector).to eq(health)
        expect(story_idea.sectorable_items.where(is_primary: true).count).to eq(1)
        expect(story_idea.primary_category).to eq(children)
        expect(story_idea.categorizable_items.where(is_primary: true).count).to eq(1)
      end
    end

    describe "GET /update" do
      it "updates own story_idea" do
        story_idea = create(:story_idea)
        patch story_idea_url(story_idea),
              params: { story_idea: { title: "Updated Title" } }
        expect(response).to redirect_to(story_idea_url(story_idea))
        expect(story_idea.reload.title).to eq("Updated Title")
      end
    end

    describe "PATCH /update funder-only" do
      it "marks the idea funder-only" do
        story_idea = create(:story_idea)
        patch story_idea_url(story_idea), params: { story_idea: { funder_only: "1" } }
        expect(story_idea.reload).to be_funder_only
      end
    end

    describe "comments and communications on the edit page" do
      let(:story_idea) { create(:story_idea, created_by: regular_user) }

      it "renders the combined comments and communications section" do
        get edit_story_idea_url(story_idea)
        expect(response.body).to include("Comments &amp; communications")
        expect(response.body).to include("Add comment")
        expect(response.body).to include("Add communication")
      end

      it "saves a new comment with its topic, authored by the current user" do
        expect {
          patch story_idea_url(story_idea),
                params: { story_idea: { comments_attributes: { "0" => { topic: "Follow-up", body: "Emailed the submitter" } } } }
        }.to change { story_idea.comments.count }.by(1)

        comment = story_idea.comments.order(:created_at).last
        expect(comment.body).to eq("Emailed the submitter")
        expect(comment.topic).to eq("Follow-up")
        expect(comment.created_by).to eq(admin)
      end

      it "logs a communication with no recipient when no author is named" do
        expect {
          patch story_idea_url(story_idea),
                params: { story_idea: { notifications_attributes: { "0" => { email_subject: "Called the submitter" } } } }
        }.to change { story_idea.notifications.count }.by(1)

        note = story_idea.notifications.last
        expect(note.noticeable).to eq(story_idea)
        expect(note.email_subject).to eq("Called the submitter")
        expect(note.recipient_email).to eq("n/a")
      end

      it "addresses a communication to the named author, not the staff member who entered it" do
        author = create(:person)
        story_idea.update!(author:)

        patch story_idea_url(story_idea),
              params: { story_idea: { notifications_attributes: { "0" => { email_subject: "Called the author" } } } }

        expect(story_idea.notifications.last.recipient_email).to eq(author.preferred_email)
      end
    end

    describe "DELETE /destroy" do
      it "can delete any story_idea" do
        story_idea = create(:story_idea, created_by: create(:user))
        expect { delete story_idea_url(story_idea) }.to change(StoryIdea, :count).by(-1)
      end
    end

    describe "POST /create" do
      it "creates StoryIdea with admin and submitter notifications" do
        admin.update!(person: create(:person))
        story_idea_count_before = StoryIdea.count
        notification_count_before = Notification.count

        post story_ideas_url, params: { story_idea: valid_attributes }

        expect(StoryIdea.count).to eq(story_idea_count_before + 1)
        expect(Notification.count).to eq(notification_count_before + 2)

        story_idea = StoryIdea.order(:id).last
        expect(story_idea).to be_present
      end

      it "creates a StoryIdea without an organization" do
        expect {
          post story_ideas_url, params: { story_idea: valid_attributes.except(:organization_id) }
        }.to change(StoryIdea, :count).by(1)
        expect(StoryIdea.order(:id).last.organization).to be_nil
      end
    end
  end

  context "as regular user" do
    before { sign_in regular_user }

    describe "GET /index" do
      it "redirects to root" do
        get story_ideas_url
        expect(response).to redirect_to(root_path)
      end
    end

    describe "GET /show" do
      it "redirects to root" do
        story_idea = create(:story_idea)
        get story_idea_url(story_idea)
        expect(response).to redirect_to(root_path)
      end

      it "shows an idea that credits them as co-author" do
        co_author = create(:user, :with_person)
        sign_in co_author
        story_idea = create(:story_idea, author: create(:person), co_author: co_author.person)

        get story_idea_url(story_idea)
        expect(response).to have_http_status(:ok)
      end
    end

    describe "GET /new" do
      it "fills in the one organization the user is currently active at" do
        person = create(:person, user: regular_user)
        current_org = create(:organization, name: "Current Arts Org")
        past_org = create(:organization, name: "Former Arts Org")
        create(:affiliation, person: person, organization: current_org, start_date: 1.year.ago)
        create(:affiliation, person: person, organization: current_org, start_date: 5.years.ago, end_date: 3.years.ago)
        create(:affiliation, person: person, organization: past_org, start_date: 3.years.ago, end_date: 2.years.ago)

        get new_story_idea_url

        page = Capybara.string(response.body)
        expect(page).to have_field("story_idea[organization_id]", type: :hidden, with: current_org.id.to_s)
        expect(page).not_to have_select("story_idea[organization_id]")
        expect(page).not_to have_text(past_org.name)
      end

      it "lets the user choose among several current organizations" do
        person = create(:person, user: regular_user)
        first_org = create(:organization, name: "First Arts Org")
        second_org = create(:organization, name: "Second Arts Org")
        past_org = create(:organization, name: "Former Arts Org")
        create(:affiliation, person: person, organization: first_org)
        create(:affiliation, person: person, organization: second_org)
        create(:affiliation, person: person, organization: past_org, inactive: true)

        get new_story_idea_url

        page = Capybara.string(response.body)
        option_values = page.all("select[name='story_idea[organization_id]'] option").map(&:value)
        expect(option_values).to eq([ "", first_org.id.to_s, second_org.id.to_s ])
      end
    end

    describe "POST /create" do
      it "creates a StoryIdea" do
        expect {
          post story_ideas_url, params: { story_idea: valid_attributes }
        }.to change(StoryIdea, :count).by(1)
      end

      it "redirects to show after create" do
        post story_ideas_url, params: { story_idea: valid_attributes }
        expect(response).to redirect_to(story_idea_url(StoryIdea.last))
      end

      it "assigns current_user as owner" do
        post story_ideas_url, params: { story_idea: valid_attributes }
        expect(StoryIdea.last.created_by).to eq(regular_user)
      end

      it "requires an organization" do
        expect {
          post story_ideas_url, params: { story_idea: valid_attributes.except(:organization_id) }
        }.not_to change(StoryIdea, :count)
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "defaults funder_only to false" do
        post story_ideas_url, params: { story_idea: valid_attributes }
        expect(StoryIdea.last).not_to be_funder_only
      end

      it "confirms to the idea's authors and an admin" do
        submitter = create(:user, :member, :with_person)
        co_author = create(:person, email: "co-author@example.com")
        sign_in submitter

        post story_ideas_url, params: { story_idea: valid_attributes.merge(co_author_id: co_author.id) }

        expect(Notification.where(noticeable: StoryIdea.last).pluck(:kind, :recipient_email, :person_id)).to contain_exactly(
          [ "idea_submitted", submitter.person.preferred_email, submitter.person.id ],
          [ "idea_submitted", "co-author@example.com", co_author.id ],
          [ "idea_submitted_fyi", Setting.programs_email, nil ]
        )
      end

      it "creates admin and submitter notifications and enqueues mailer jobs" do
        submitter = create(:user, :member, :with_person)
        sign_in submitter
        clear_enqueued_jobs

        expect {
          post story_ideas_url, params: { story_idea: valid_attributes }
        }.to change(StoryIdea, :count).by(1)
                                      .and change(Notification, :count).by(2)

        story_idea = StoryIdea.last
        notifications = Notification.where(noticeable: story_idea).order(:id)

        admin_notification = notifications.find_by(kind: "idea_submitted_fyi")
        expect(admin_notification.recipient_role).to eq("admin")

        submitter_notification = notifications.find_by(kind: "idea_submitted")
        expect(submitter_notification.recipient_role).to eq("person")
        expect(submitter_notification.recipient_email).to eq(submitter.email)

        expect(enqueued_jobs.map { |j| j[:job] })
          .to include(NotificationMailerJob)
      end
    end

    describe "primary sector and category" do
      let(:health) { create(:sector, :published, name: "Healthcare") }
      let(:education) { create(:sector, :published, name: "Education") }
      let(:population) { create(:category_type, :published, name: CategoriesTaggable::STORY_POPULATION_CATEGORY_TYPE) }
      let(:children) { create(:category, :published, name: "Children", category_type: population) }
      let(:teens) { create(:category, :published, name: "Teens", category_type: population) }

      it "marks the starred sector and story population primary" do
        post story_ideas_url, params: { story_idea: valid_attributes.merge(
          sector_ids: [ health.id, education.id ], primary_sector_id: health.id,
          category_ids: [ children.id, teens.id ], primary_category_id: children.id
        ) }

        story_idea = StoryIdea.last
        expect(story_idea.sectors).to contain_exactly(health, education)
        expect(story_idea.primary_sector).to eq(health)
        expect(story_idea.primary_category).to eq(children)
      end

      it "offers the star on the share form" do
        sector = create(:sector, :published)

        get new_story_idea_url

        expect(response.body).to include("story_idea_primary_sector_id_#{sector.id}")
      end
    end

    describe "POST /create with invalid params" do
      it "does not create StoryIdea" do
        expect {
          post story_ideas_url, params: { story_idea: invalid_attributes }
        }.not_to change(StoryIdea, :count)
      end

      it "renders a response with 422 status (i.e. to display the 'new' template)" do
        post story_ideas_url, params: { story_idea: invalid_attributes }
        expect(response).to have_http_status(:unprocessable_content)
      end
    end

    describe "PATCH /update" do
      let(:story_idea) { create(:story_idea, created_by: regular_user) }

      it "cannot update even own story_idea" do
        original_title = story_idea.title
        patch story_idea_url(story_idea),
              params: { story_idea: { title: "Updated Title" } }
        expect(response).to redirect_to(root_path)
        expect(story_idea.reload.title).to eq(original_title)
      end

      it "redirects to root" do
        story_idea = StoryIdea.create! valid_attributes
        patch story_idea_url(story_idea), params: { story_idea: valid_attributes }
        story_idea.reload
        expect(response).to redirect_to(root_path)
      end

      it "cannot update someone else's story_idea" do
        other_story_idea = create(:story_idea, created_by: create(:user))

        patch story_idea_url(other_story_idea),
              params: { story_idea: { title: "Hack Attempt" } }

        expect(response).to redirect_to(root_path)
      end
    end

    describe "DELETE /destroy" do
      it "cannot delete own story_idea" do
        story_idea = create(:story_idea, created_by: regular_user)

        expect {
          delete story_idea_url(story_idea)
        }.not_to change(StoryIdea, :count)
      end

      it "cannot delete someone else's story_idea" do
        story_idea = create(:story_idea, created_by: create(:user))

        delete story_idea_url(story_idea)

        expect(response).to redirect_to(root_path)
      end
    end
  end

  context "as regular user who is an owner of a story_idea" do
    before { sign_in regular_user }

    describe "GET /show" do
      it "renders successfully if owner" do
        story_idea = create(:story_idea, created_by: regular_user)
        get story_idea_url(story_idea)
        expect(response).to be_successful
      end

      it "renders the organization as plain text and the creator as a link" do
        person = create(:person, user: regular_user)
        AccountRoles.grant!(regular_user, :basic)
        org = create(:organization, name: "Community Arts Project")
        story_idea = create(:story_idea, created_by: regular_user, author: person, organization: org)

        get story_idea_url(story_idea)

        page = Capybara.string(response.body)
        expect(page).to have_text(org.name)
        expect(page).not_to have_link(org.name)
        expect(page).to have_link(regular_user.name, href: person_path(person))
      end

      it "shows a workshop the owner can't open as plain text, under the idea's own title" do
        draft_workshop = create(:workshop, :unpublished)
        story_idea = create(:story_idea, created_by: regular_user, workshop: nil)
        story_idea.story_idea_workshops.create!(workshop: draft_workshop, external_workshop_title: "Teen variant")

        get story_idea_url(story_idea)

        page = Capybara.string(response.body)
        expect(page).to have_text("Teen variant")
        expect(page).to have_no_link("Teen variant")
      end

      it "renders the creator as plain text when they have no person record" do
        story_idea = create(:story_idea, created_by: regular_user)

        get story_idea_url(story_idea)

        page = Capybara.string(response.body)
        expect(page).to have_text(regular_user.name)
        expect(page).not_to have_link(regular_user.name)
      end
    end
  end

  context "as guest" do
    describe "GET /index" do
      it "redirects to new user session path" do
        get story_ideas_url
        expect(response).to redirect_to(new_user_session_path)
      end
    end

    describe "GET /show" do
      it "redirects to new user session path" do
        story_idea = create(:story_idea)
        get story_idea_url(story_idea)
        expect(response).to redirect_to(new_user_session_path)
      end
    end

    describe "GET /new" do
      it "redirects to new user session path" do
        get new_story_idea_url
        expect(response).to redirect_to(new_user_session_path)
      end
    end

    describe "POST /create" do
      it "does not create a StoryIdea and redirects to new user session path" do
        expect {
          post story_ideas_url, params: { story_idea: valid_attributes }
        }.not_to change(StoryIdea, :count)

        expect(response).to redirect_to(new_user_session_path)
      end
    end

    describe "PATCH /update" do
      it "does not update StoryIdea and redirects to new user session path" do
        story_idea = create(:story_idea, title: "Original Title")

        patch story_idea_url(story_idea),
              params: { story_idea: { title: "Updated Title" } }

        expect(response).to redirect_to(new_user_session_path)
        expect(story_idea.reload.title).to eq("Original Title")
      end
    end

    describe "DELETE /destroy" do
      it "does not delete StoryIdea and redirects to new user session path" do
        story_idea = create(:story_idea)

        expect {
          delete story_idea_url(story_idea)
        }.not_to change(StoryIdea, :count)

        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end
end
