require "rails_helper"

RSpec.describe "/workshop_variation_ideas", type: :request do
  let(:regular_user) { create(:user, :member) }
  let(:admin)        { create(:user, super_user: true) }
  let(:workshop)     { create(:workshop) }
  let(:organization) { create(:organization) }
  let(:windows_type) { create(:windows_type) }

  let(:valid_attributes) do
    {
      name: "Mindful Art Variation",
      rhino_body: "<p>A variation focusing on mindfulness and relaxation.</p>",
      youtube_url: "https://www.youtube.com/watch?v=example",
      permission_given: true,
      author_credit_preference: "full_name",
      workshop_id: workshop.id,
      organization_id: organization.id,
      windows_type_id: windows_type.id,
      created_by_id: regular_user.id,
      updated_by_id: regular_user.id
    }
  end

  let(:invalid_attributes) do
    {
      name: "",
      workshop_id: nil,
      created_by_id: nil
    }
  end

  before do
    allow(NotificationServices::CreateNotification).to receive(:call)
  end

  # ============================================================
  # ADMIN
  # ============================================================

  context "as an admin" do
    before { sign_in admin }

    describe "GET /index" do
      it "renders successfully" do
        create(:workshop_variation_idea, valid_attributes)
        get workshop_variation_ideas_path
        expect(response).to have_http_status(:ok)
      end
    end

    describe "GET /show" do
      it "renders successfully" do
        idea = create(:workshop_variation_idea, valid_attributes)
        get workshop_variation_idea_path(idea)
        expect(response).to have_http_status(:ok)
      end

      it "renders the organization as a link and the author credit as an edit-person link" do
        creator_person = create(:person, user: regular_user)
        org = create(:organization, name: "Community Arts Project")
        idea = create(:workshop_variation_idea, valid_attributes.merge(organization_id: org.id, author: creator_person))

        get workshop_variation_idea_path(idea)

        page = Capybara.string(response.body)
        expect(page).to have_link(org.name, href: organization_path(org))
        expect(page).to have_link(regular_user.name, href: edit_person_path(creator_person))
      end
    end

    describe "GET /new" do
      it "renders successfully" do
        get new_workshop_variation_idea_path
        expect(response).to have_http_status(:ok)
      end
    end

    describe "GET /edit" do
      it "renders successfully" do
        idea = create(:workshop_variation_idea, valid_attributes)
        get edit_workshop_variation_idea_path(idea)
        expect(response).to have_http_status(:ok)
      end
    end

    describe "POST /create" do
      context "with valid params" do
        it "creates a WorkshopVariationIdea" do
          expect {
            post workshop_variation_ideas_path, params: { workshop_variation_idea: valid_attributes }
          }.to change(WorkshopVariationIdea, :count).by(1)

          expect(response).to redirect_to(workshop_variation_idea_path(WorkshopVariationIdea.last))
        end

        it "sends the author's confirmation and the admin FYI" do
          submitter = create(:user, :with_person, super_user: true)
          sign_in submitter

          expect(NotificationServices::CreateNotification).to receive(:call).with(
            hash_including(
              kind: :idea_submitted_fyi,
              recipient_role: :admin
            )
          )
          expect(NotificationServices::CreateNotification).to receive(:call).with(
            hash_including(
              kind: :idea_submitted,
              recipient_role: :person,
              person: submitter.person,
              recipient_email: submitter.email
            )
          )

          post workshop_variation_ideas_path, params: { workshop_variation_idea: valid_attributes }
        end
      end

      context "with invalid params" do
        it "does not create and returns 422" do
          expect {
            post workshop_variation_ideas_path, params: { workshop_variation_idea: invalid_attributes }
          }.not_to change(WorkshopVariationIdea, :count)

          expect(response).to have_http_status(:unprocessable_content)
        end
      end

      context "when RecordNotUnique is raised" do
        it "handles it gracefully" do
          allow_any_instance_of(WorkshopVariationIdea).to receive(:save).and_raise(
            ActiveRecord::RecordNotUnique.new("Duplicate entry")
          )

          expect {
            post workshop_variation_ideas_path, params: { workshop_variation_idea: valid_attributes }
          }.not_to change(WorkshopVariationIdea, :count)

          expect(response).to have_http_status(:unprocessable_content)
        end
      end
    end

    describe "PATCH /update" do
      it "updates the workshop variation idea" do
        idea = create(:workshop_variation_idea, valid_attributes)

        patch workshop_variation_idea_path(idea),
              params: { workshop_variation_idea: { name: "Updated Name" } }

        expect(idea.reload.name).to eq("Updated Name")
        expect(response).to redirect_to(workshop_variation_idea_path(idea))
      end

      it "handles RecordNotUnique gracefully" do
        idea = create(:workshop_variation_idea, valid_attributes)

        allow_any_instance_of(WorkshopVariationIdea).to receive(:update).and_raise(
          ActiveRecord::RecordNotUnique.new("Duplicate entry")
        )

        patch workshop_variation_idea_path(idea),
              params: { workshop_variation_idea: { name: "Updated Name" } }

        expect(response).to have_http_status(:unprocessable_content)
      end
    end

    describe "DELETE /destroy" do
      it "destroys the workshop variation idea" do
        idea = create(:workshop_variation_idea, valid_attributes)

        expect {
          delete workshop_variation_idea_path(idea)
        }.to change(WorkshopVariationIdea, :count).by(-1)

        expect(response).to redirect_to(workshop_variation_ideas_path)
      end
    end
  end

  # ============================================================
  # REGULAR USER
  # ============================================================

  context "as a regular user" do
    before { sign_in regular_user }

    describe "GET /index" do
      it "redirects to root" do
        get workshop_variation_ideas_path
        expect(response).to redirect_to(root_path)
      end
    end

    describe "GET /show" do
      it "renders owned workshop_variation_idea successfully" do
        idea = create(:workshop_variation_idea, valid_attributes) # owner == regular_user
        get workshop_variation_idea_path(idea)
        expect(response).to have_http_status(:ok)
      end

      it "renders the organization as plain text and the author as a link" do
        person = create(:person, user: regular_user)
        AccountRoles.grant!(regular_user, :basic)
        org = create(:organization, name: "Community Arts Project")
        idea = create(:workshop_variation_idea, valid_attributes.merge(organization_id: org.id, author: person))

        get workshop_variation_idea_path(idea)

        page = Capybara.string(response.body)
        expect(page).to have_text(org.name)
        expect(page).not_to have_link(org.name)
        expect(page).to have_link(regular_user.name, href: person_path(person))
      end

      it "shows the facilitator author credit, not the submitting account, when the creator has no person record" do
        idea = create(:workshop_variation_idea, valid_attributes)

        get workshop_variation_idea_path(idea)

        page = Capybara.string(response.body)
        expect(page).not_to have_text(regular_user.name)
        expect(page).to have_text(AuthorCreditable::FACILITATOR_AUTHOR_LABEL)
      end

      it "redirects from another's workshop_variation_idea to root" do
        idea = create(:workshop_variation_idea, valid_attributes.merge(created_by_id: admin.id))
        get workshop_variation_idea_path(idea)
        expect(response).to redirect_to(root_path)
      end
    end

    describe "GET /new" do
      it "renders successfully" do
        get new_workshop_variation_idea_path
        expect(response).to have_http_status(:ok)
      end

      it "offers only organizations the user is currently active at" do
        person = create(:person, user: regular_user)
        current_org = create(:organization, name: "Current Arts Org")
        past_org = create(:organization, name: "Former Arts Org")
        create(:affiliation, person: person, organization: current_org, start_date: 1.year.ago)
        create(:affiliation, person: person, organization: current_org, start_date: 5.years.ago, end_date: 3.years.ago)
        create(:affiliation, person: person, organization: past_org, start_date: 3.years.ago, end_date: 2.years.ago)

        get new_workshop_variation_idea_path

        page = Capybara.string(response.body)
        expect(page).to have_field("workshop_variation_idea[organization_id]", type: :hidden, with: current_org.id.to_s)
        expect(page).not_to have_select("workshop_variation_idea[organization_id]")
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

        get new_workshop_variation_idea_path

        page = Capybara.string(response.body)
        option_values = page.all("select[name='workshop_variation_idea[organization_id]'] option").map(&:value)
        expect(option_values).to eq([ "", first_org.id.to_s, second_org.id.to_s ])
      end
    end

    describe "POST /create" do
      context "with valid params" do
        it "creates a WorkshopVariationIdea" do
          expect {
            post workshop_variation_ideas_path,
                 params: { workshop_variation_idea: valid_attributes }
          }.to change(WorkshopVariationIdea, :count).by(1)

          expect(response).to redirect_to(workshop_variation_idea_path(WorkshopVariationIdea.last))
        end
      end

      context "with invalid params" do
        it "does not create and returns 422" do
          expect {
            post workshop_variation_ideas_path,
                 params: { workshop_variation_idea: invalid_attributes }
          }.not_to change(WorkshopVariationIdea, :count)

          expect(response).to have_http_status(:unprocessable_content)
        end
      end
    end

    describe "PATCH /update" do
      it "does not update with valid params" do
        idea = create(:workshop_variation_idea, valid_attributes)
        original_name = idea.name

        patch workshop_variation_idea_path(idea),
              params: { workshop_variation_idea: { name: "Updated Name" } }

        expect(idea.reload.name).to eq(original_name)
        expect(response).to redirect_to(root_path)
      end
    end

    describe "DELETE /destroy" do
      it "does not destroy the idea" do
        idea = create(:workshop_variation_idea, valid_attributes)

        expect {
          delete workshop_variation_idea_path(idea)
        }.not_to change(WorkshopVariationIdea, :count)

        expect(response).to redirect_to(root_path)
      end
    end
  end

  # ============================================================
  # GUEST
  # ============================================================

  context "as a guest" do
    describe "GET /index" do
      it "redirects to new user session path" do
        get workshop_variation_ideas_path
        expect(response).to redirect_to(new_user_session_path)
      end
    end

    describe "GET /new" do
      it "redirects to new user session path" do
        get new_workshop_variation_idea_path
        expect(response).to redirect_to(new_user_session_path)
      end
    end

    describe "POST /create" do
      it "does not create and redirects to new user session path" do
        expect {
          post workshop_variation_ideas_path,
               params: { workshop_variation_idea: valid_attributes }
        }.not_to change(WorkshopVariationIdea, :count)

        expect(response).to redirect_to(new_user_session_path)
      end
    end

    describe "PATCH /update" do
      it "redirects to new user session path" do
        idea = create(:workshop_variation_idea, valid_attributes)

        patch workshop_variation_idea_path(idea),
              params: { workshop_variation_idea: { name: "Updated" } }

        expect(response).to redirect_to(new_user_session_path)
      end
    end

    describe "DELETE /destroy" do
      it "does not delete and redirects to new user session path" do
        idea = create(:workshop_variation_idea, valid_attributes)

        expect {
          delete workshop_variation_idea_path(idea)
        }.not_to change(WorkshopVariationIdea, :count)

        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end
end
