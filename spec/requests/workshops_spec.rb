require 'rails_helper'

RSpec.describe "/workshops", type: :request do
  # --- SECTORS ---------------------------------------------------------------
  describe "sector saving via sector_ids" do
    let(:admin) { create(:user, :admin) }
    let!(:sector) { create(:sector, :published) }
    let!(:windows_type) { create(:windows_type) }

    before { sign_in admin }

    it "saves sectors via sector_ids on create" do
      post workshops_url, params: {
        workshop: {
          title: "Sector Test Workshop",
          windows_type_id: windows_type.id,
          category_ids: [ "" ],
          sector_ids: [ "", sector.id.to_s ]
        }
      }

      expect(Workshop.last.sectors).to include(sector)
    end

    it "redirects with 303 See Other so Turbo advances past the form" do
      post workshops_url, params: {
        workshop: {
          title: "See Other Workshop",
          windows_type_id: windows_type.id,
          category_ids: [ "" ]
        }
      }

      expect(response).to have_http_status(:see_other)
    end

    it "updates sectors via sector_ids on update" do
      workshop = create(:workshop)
      second_sector = create(:sector, :published)

      patch workshop_url(workshop), params: {
        workshop: {
          title: workshop.title,
          category_ids: [ "" ],
          sector_ids: [ "", second_sector.id.to_s ]
        }
      }

      workshop.reload
      expect(workshop.sectors).to include(second_sector)
      expect(workshop.sectors).not_to include(sector)
    end
  end

  describe "FileMaker code" do
    let(:admin) { create(:user, :admin) }
    let(:workshop) { create(:workshop) }

    before { sign_in admin }

    it "renders the FileMaker code field on edit" do
      get edit_workshop_url(workshop)

      expect(response.body).to include("workshop[filemaker_code]")
    end

    it "links an archived code to the FileMaker workshops archive" do
      FmWorkshop.create!(fm_id: "W123", data: {})
      workshop.update!(filemaker_code: "W123")

      get edit_workshop_url(workshop)

      expect(response.body).to include(fm_archive_path("W123", table: "workshops"))
    end

    it "updates the FileMaker code" do
      patch workshop_url(workshop), params: {
        workshop: { title: workshop.title, category_ids: [ "" ], filemaker_code: "W123" }
      }

      expect(workshop.reload.filemaker_code).to eq("W123")
    end
  end

  # --- STORIES THAT USE THIS WORKSHOP ----------------------------------------
  describe "GET /show stories section" do
    let(:user) { create(:user, :member) }
    let(:workshop) { create(:workshop, published: true) }
    let(:frame_headers) { { "Turbo-Frame" => "show_lazy" } }

    before { sign_in user }

    it "lists published stories linked to the workshop and omits unrelated ones" do
      linked = create(:story, :published, workshop: workshop, title: "Linked story")
      unrelated = create(:story, :published, title: "Unrelated story")

      get workshop_url(workshop), headers: frame_headers

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("show_lazy")
      expect(response.body).to include("Stories that use this workshop")
      expect(response.body).to include(linked.title)
      expect(response.body).not_to include(unrelated.title)
    end

    it "marks a spotlight story with the facilitator's name in their preferred format" do
      facilitator = create(:person, first_name: "Rosa", last_name: "Quintero", display_name_preference: "first_name_last_initial")
      create(:story, :published, workshop: workshop, spotlighted_facilitator: facilitator, title: "Spotlight story")

      get workshop_url(workshop), headers: frame_headers

      card = Nokogiri::HTML(response.body).css("#workshopStories .card-link").find { |c| c.text.include?("Spotlight story") }
      expect(card.text.squish).to include("Spotlighted facilitator: Rosa Q.")
      expect(card.text).not_to include("Quintero")
    end

    it "leaves the spotlight mark off a story with no spotlighted facilitator" do
      create(:story, :published, workshop: workshop, title: "Plain story")

      get workshop_url(workshop), headers: frame_headers

      expect(response.body).not_to include("Spotlighted facilitator")
    end

    it "sends story cards to the Story Share page" do
      story = create(:story, :published, workshop: workshop, title: "Shared story")

      get workshop_url(workshop), headers: frame_headers

      expect(Capybara.string(response.body))
        .to have_css("a.card-link[href='#{story_share_path(story, return_to: "workshop", workshop_id: workshop.id)}']")
    end

    it "sends a funder-only story card to the portal story page, since Story Share never shows it" do
      sign_in create(:user, :admin)
      story = create(:story, :published, :funder_only, workshop: workshop, title: "Funder story")

      get workshop_url(workshop), headers: frame_headers

      expect(Capybara.string(response.body)).to have_css("a.card-link[href='#{story_path(story)}']")
    end

    it "points the new-story link back at this workshop" do
      sign_in create(:user, :admin)
      create(:story, :published, workshop: workshop)

      get workshop_url(workshop), headers: frame_headers

      expect(response.body).to include("return_to=workshop")
    end

    it "lists a story once when it links the workshop under two titles" do
      story = create(:story, :published, workshop: nil, title: "Repeat story")
      story.story_workshops.create!(workshop: workshop)
      story.story_workshops.create!(workshop: workshop, external_workshop_title: "Teen variant")

      get workshop_url(workshop), headers: frame_headers

      expect(response.body.scan(story.title).size).to eq(1)
    end

    it "credits the story's author on the card" do
      author = create(:person, first_name: "Cathy", last_name: "Stern")
      create(:story, :published, workshop: workshop, author: author, title: "Credited story")

      get workshop_url(workshop), headers: frame_headers

      expect(response.body).to include("Cathy")
    end

    it "renders without error for a linked story missing its image and organization" do
      create(:story, :published, workshop: workshop, organization: nil, title: "Imageless story")

      get workshop_url(workshop), headers: frame_headers

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("show_lazy")
      expect(response.body).to include("Imageless story")
    end
  end

  describe "GET /edit stories panel" do
    let(:admin) { create(:user, :admin) }
    let(:workshop) { create(:workshop) }

    before { sign_in admin }

    it "starts collapsed when no stories are linked" do
      get edit_workshop_url(workshop)

      panel = Nokogiri::HTML(response.body).at("#stories")
      expect(panel["class"]).to include("hidden")
    end

    it "starts expanded when a story is already linked" do
      create(:story_workshop, workshop: workshop)

      get edit_workshop_url(workshop)

      panel = Nokogiri::HTML(response.body).at("#stories")
      expect(panel["class"]).not_to include("hidden")
    end
  end

  # --- SECTOR FILTER LABELS --------------------------------------------------
  describe "sector filter dropdown labels" do
    let(:admin) { create(:user, :admin) }
    let!(:sector) { create(:sector, :published, name: "LGBTQIA+") }

    before { sign_in admin }

    it "renders sector names with their canonical casing, not sentence case" do
      get workshops_url

      expect(response.body).to include("LGBTQIA+")
      expect(response.body).not_to include("Lgbtqia+")
    end
  end

  describe "applied filters list" do
    let(:admin) { create(:user, :admin) }

    def applied_filters
      stream = Nokogiri::HTML(response.body).at_css("turbo-stream[target='filters_applied'] template")
      Capybara.string(stream&.inner_html || response.body).find("#filters_applied").text.squish
    end

    before { sign_in admin }

    it "lists each checked visibility option" do
      get workshops_url, params: { unpublished: "true", featured: "true", publicly_visible: "true" }

      expect(applied_filters).to include("Featured", "Publicly visible", "Unpublished")
      expect(applied_filters).not_to include("None")
    end

    it "lists every filter type from the results frame" do
      windows_type = create(:windows_type, :adult)
      category = create(:category, name: "Grief")
      sector = create(:sector, :published, name: "Veterans")

      get workshops_url,
          params: { windows_types: { windows_type.id => windows_type.id }, categories: { category.id => category.id },
                    sectors: { sector.id => sector.id }, category_names_all: "Anger--Hope", windows_type_name: "adult",
                    published: "true", title: "Clay", author_name: "Ana", query: "paint" },
          headers: { "Turbo-Frame" => "workshops_results" }

      expect(response).to have_http_status(:ok)
      expect(applied_filters).to include(
        windows_type.short_name, "Grief", "Veterans", "Anger", "Hope", "Windows audience: adult",
        "Published", "Title: Clay", "Author: Ana", "Full-text: paint"
      )
    end

    it "shows None when nothing is filtered" do
      get workshops_url

      expect(applied_filters).to include("None")
    end
  end

  # --- DESTROY ---------------------------------------------------------------
  describe "DELETE /destroy" do
    let(:user) { create(:user) }
    let(:admin) { create(:user, :admin) }
    let(:workshop) { create(:workshop, created_by: user) }

    context "when current_user is an admin" do
      before do
        sign_in admin
        workshop  # Ensure workshop is persisted before the test
      end

      it "destroys the workshop and redirects to workshops_path" do
        expect {
          delete workshop_path(workshop)
        }.to change(Workshop, :count).by(-1)

        expect(response).to redirect_to(workshops_path)
        follow_redirect!
        expect(response.body).to include("Workshop was successfully destroyed.")
      end
    end

    context "when current_user is not an admin" do
      before do
        sign_in user
        workshop  # Ensure workshop is persisted before the test
      end

      it "does not destroy the workshop and redirects to root" do
        expect {
          delete workshop_path(workshop), headers: { "HTTP_REFERER" => edit_workshop_path(workshop) }
        }.not_to change(Workshop, :count)

        expect(response).to redirect_to(root_path)
        follow_redirect!
        expect(flash[:alert]).to include("You are not authorized to perform this action")
      end

      it "does not destroy the workshop and redirects to root" do
        expect {
          delete workshop_path(workshop), headers: { "HTTP_REFERER" => workshop_path(workshop) }
        }.not_to change(Workshop, :count)

        expect(response).to redirect_to(root_path)
        follow_redirect!
        expect(flash[:alert]).to include("You are not authorized to perform this action")
      end

      it "does not destroy the workshop and redirects to root" do
        expect {
          delete workshop_path(workshop)
        }.not_to change(Workshop, :count)

        expect(response).to redirect_to(root_path)
        follow_redirect!
        expect(flash[:alert]).to include("You are not authorized to perform this action")
      end
    end
  end

  # --- RECORD NOT UNIQUE HANDLING -----------------------------------------------
  describe "author crediting" do
    let(:admin) { create(:user, :admin) }
    let!(:windows_type) { create(:windows_type) }

    before { sign_in admin }

    it "records the current user as created_by regardless of the submitted value" do
      someone_else = create(:user)
      post workshops_url, params: {
        workshop: { title: "Audit Workshop", windows_type_id: windows_type.id,
                    category_ids: [ "" ], created_by_id: someone_else.id }
      }

      expect(Workshop.last.created_by).to eq(admin)
    end

    it "assigns the chosen person as author" do
      facilitator = create(:person)
      post workshops_url, params: {
        workshop: { title: "Authored Workshop", windows_type_id: windows_type.id,
                    category_ids: [ "" ], author_id: facilitator.id }
      }

      expect(Workshop.last.author).to eq(facilitator)
    end
  end

  describe "RecordNotUnique handling" do
    let(:admin) { create(:user, :admin) }

    before { sign_in admin }

    describe "POST /create" do
      it "handles RecordNotUnique gracefully" do
        allow_any_instance_of(Workshop).to receive(:save).and_raise(
          ActiveRecord::RecordNotUnique.new("Duplicate entry")
        )

        expect {
          post workshops_url, params: {
            workshop: { title: "Test Workshop", category_ids: [ "" ] }
          }
        }.not_to change(Workshop, :count)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Unable to save the workshop")
      end
    end

    describe "PATCH /update" do
      it "handles RecordNotUnique gracefully" do
        workshop = create(:workshop)

        allow_any_instance_of(Workshop).to receive(:save).and_raise(
          ActiveRecord::RecordNotUnique.new("Duplicate entry")
        )

        patch workshop_url(workshop), params: {
          workshop: { title: "Updated Title", category_ids: [ "" ] }
        }

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Unable to update the workshop")
      end
    end
  end

  describe "organization handling" do
    let(:admin) { create(:user, :admin) }
    let(:windows_type) { create(:windows_type) }
    let(:organization) { create(:organization, name: "Hope Harbor") }

    before { sign_in admin }

    describe "GET /new" do
      it "offers all organizations in the dropdown with a blank prompt when multiple exist" do
        first_org = create(:organization, name: "First Community")
        second_org = create(:organization, name: "Second Community")

        get new_workshop_url

        page = Capybara.string(response.body)
        option_values = page.all("select[name='workshop[organization_id]'] option").map(&:value)
        expect(option_values).to include(first_org.id.to_s, second_org.id.to_s)
        expect(option_values).to include("")
      end

      it "prefills organization_id in select dropdown when multiple organizations exist" do
        create(:organization, name: "Another Org")
        idea = create(:workshop_idea, organization: organization, windows_type: windows_type)

        get new_workshop_url(workshop_idea_id: idea.id)

        expect(response).to have_http_status(:ok)
        page = Capybara.string(response.body)
        expect(page).to have_select("workshop[organization_id]", selected: organization.type_name)
      end

      it "labels each workshop idea parent option with its author, not the staff member who entered it" do
        staff = create(:user, :with_person)
        author = create(:person, first_name: "Alexis", last_name: "Rosales", display_name_preference: "full_name")
        create(:workshop_idea, title: "Monster masks", created_by: staff, author:)

        get new_workshop_url

        option = Capybara.string(response.body).find("select[name='workshop[workshop_idea_id]'] option", text: /Monster masks/)
        expect(option.text).to include("Alexis Rosales")
        expect(option.text).not_to include(staff.person.full_name)
      end

      it "uses a hidden field for organization_id when only one organization exists" do
        idea = create(:workshop_idea, organization: organization, windows_type: windows_type)

        get new_workshop_url(workshop_idea_id: idea.id)

        expect(response).to have_http_status(:ok)
        page = Capybara.string(response.body)
        expect(page).to have_field("workshop[organization_id]", type: :hidden, with: organization.id.to_s)
      end
    end

    describe "promoting a workshop idea" do
      let(:author) { create(:person, email: "author@example.com") }
      let(:idea) { create(:workshop_idea, author: author) }
      let(:promotion) do
        { title: "From an idea", windows_type_id: windows_type.id, author_id: author.id, workshop_idea_id: idea.id, category_ids: [ "" ] }
      end
      let(:notices) { Notification.where(noticeable: Workshop.last).pluck(:kind, :recipient_email) }

      before { create(:gallery_asset, :with_file, owner: idea) }

      it "shows the idea's tags checked and offers its attachments" do
        sector = create(:sector, :published)
        idea.update!(sectors: [ sector ])

        get new_workshop_url(workshop_idea_id: idea.id)

        page = Capybara.string(response.body)
        expect(page).to have_checked_field("workshop_sector_ids_#{sector.id}")
        expect(page).to have_checked_field("promote_idea_assets")
        expect(page).to have_link(idea.title)
      end

      it "opens when a workshop sharing the idea's id has a series" do
        child = create(:workshop)
        shared_id = [ child.id, idea.id ].max + 1
        WorkshopSeriesMembership.create!(workshop_parent: create(:workshop, id: shared_id), workshop_child: child, position: 1)

        get new_workshop_url(workshop_idea_id: create(:workshop_idea, id: shared_id).id)

        expect(response).to have_http_status(:ok)
      end

      it "makes the idea's first gallery file the workshop's primary asset" do
        post workshops_url, params: { workshop: promotion, promote_idea_assets: "true" }

        expect(Workshop.last.primary_asset.file).to be_attached
      end

      it "keeps the attachments box and picked tags after a failed save" do
        sector = create(:sector, :published)
        post workshops_url, params: { workshop: promotion.merge(title: "", sector_ids: [ "", sector.id ]), promote_idea_assets: "true" }

        page = Capybara.string(response.body)
        expect(page).to have_checked_field("promote_idea_assets")
        expect(page).to have_checked_field("workshop_sector_ids_#{sector.id}")
      end

      it "stays quiet until the workshop is published, then emails the author and staff once" do
        post workshops_url, params: { workshop: promotion }
        workshop = Workshop.last
        expect(workshop.notifications).to be_empty

        patch workshop_url(workshop), params: { workshop: { published: "1", category_ids: [ "" ] } }
        patch workshop_url(workshop), params: { workshop: { published: "0", category_ids: [ "" ] } }
        patch workshop_url(workshop), params: { workshop: { published: "1", category_ids: [ "" ] } }

        expect(notices).to contain_exactly(
          [ "workshop_promoted", "author@example.com" ],
          [ "workshop_promoted_fyi", Setting.programs_email ]
        )
      end

      it "emails when the workshop is created already published" do
        post workshops_url, params: { workshop: promotion.merge(published: "1") }

        expect(notices.map(&:first)).to contain_exactly("workshop_promoted", "workshop_promoted_fyi")
      end

      it "sends nothing for a workshop that didn't come from an idea" do
        post workshops_url, params: { workshop: promotion.merge(workshop_idea_id: "", published: "1") }

        expect(notices).to be_empty
      end
    end

    describe "POST /create" do
      it "creates a workshop with an organization" do
        expect {
          post workshops_url, params: {
            workshop: {
              title: "Org Workshop",
              windows_type_id: windows_type.id,
              organization_id: organization.id,
              category_ids: [ "" ]
            }
          }
        }.to change(Workshop, :count).by(1)

        expect(Workshop.last.organization).to eq(organization)
      end

      it "creates a workshop without an organization" do
        expect {
          post workshops_url, params: {
            workshop: {
              title: "No Org Workshop",
              windows_type_id: windows_type.id,
              organization_id: "",
              category_ids: [ "" ]
            }
          }
        }.to change(Workshop, :count).by(1)

        expect(Workshop.last.organization).to be_nil
      end
    end

    describe "PATCH /update" do
      it "updates the workshop's organization" do
        workshop = create(:workshop, organization: nil)

        patch workshop_url(workshop), params: {
          workshop: {
            title: workshop.title,
            organization_id: organization.id,
            category_ids: [ "" ]
          }
        }

        expect(workshop.reload.organization).to eq(organization)
      end

      it "allows clearing the organization" do
        workshop = create(:workshop, organization: organization)

        patch workshop_url(workshop), params: {
          workshop: {
            title: workshop.title,
            organization_id: "",
            category_ids: [ "" ]
          }
        }

        expect(workshop.reload.organization).to be_nil
      end
    end

    describe "GET /show" do
      it "displays the organization name when present" do
        workshop = create(:workshop, organization: organization, published: true)

        get workshop_url(workshop)

        expect(response.body).to include(organization.name)
      end

      it "does not error when organization is nil" do
        workshop = create(:workshop, organization: nil, published: true)

        get workshop_url(workshop)

        expect(response).to have_http_status(:ok)
      end
    end

    describe "GET /index" do
      it "displays the organization name in results row when present" do
        workshop = create(:workshop, organization: organization, published: true)

        get workshops_url, headers: { "Turbo-Frame" => "workshops_results" }

        expect(response.body).to include(organization.name)
      end

      it "does not error when organization is nil" do
        create(:workshop, organization: nil, published: true)

        get workshops_url, headers: { "Turbo-Frame" => "workshops_results" }

        expect(response).to have_http_status(:ok)
      end

      it "checks the chosen sort on the sort strip" do
        get workshops_url, params: { sort: "popularity" }

        page = Capybara.string(response.body)
        expect(page).to have_css("input[type=radio][name=sort][value=popularity][checked]", visible: :all)
        expect(page).to have_css("label", text: "Author")
      end
    end
  end
end
