require "rails_helper"

RSpec.describe "/workshop_logs", type: :request do
  include ActiveJob::TestHelper

  let(:user)         { create(:user) }
  let(:windows_type) { create(:windows_type) }
  let(:workshop)     { create(:workshop) }
  let(:organization) { create(:organization) }

  let(:valid_attributes) do
    {
      workshop_held_on: Date.current,
      workshop_id: workshop.id,
      organization_id: organization.id,
      windows_type_id: windows_type.id,
      created_by_id: user.id,

      children_first_time: 3,
      children_ongoing: 5,
      teens_first_time: 2,
      teens_ongoing: 4,
      adults_first_time: 1,
      adults_ongoing: 6
    }
  end

  let(:external_title_attributes) do
    {
      workshop_held_on: Date.current,
      workshop_id: nil,
      external_workshop_title: "Community Art Workshop",
      organization_id: organization.id,
      windows_type_id: windows_type.id,
      created_by_id: user.id,
      children_first_time: 1,
      children_ongoing: 2,
      teens_first_time: 0,
      teens_ongoing: 0,
      adults_first_time: 0,
      adults_ongoing: 3
    }
  end

  let(:invalid_attributes) do
    {
      workshop_held_on: nil,
      workshop_id: nil
    }
  end

  before do
    sign_in user
    clear_enqueued_jobs
  end

  describe "GET /show" do
    it "links the organization when the viewer can see it and the creator as a link (non-admin, non-production)" do
      person = create(:person, user: user)
      create(:affiliation, :facilitator, person: person, organization: organization)
      workshop_log = create(:workshop_log, created_by: user, author: person, organization: organization,
                            workshop: workshop, windows_type: windows_type, workshop_held_on: 1.day.ago)

      get workshop_log_path(workshop_log)

      page = Capybara.string(response.body)
      expect(page).to have_link(organization.name, href: organization_path(organization))
      expect(page).to have_link(user.name, href: person_path(person))
    end

    it "renders the organization as plain text in production (non-admin)" do
      allow(Rails.env).to receive(:production?).and_return(true)
      person = create(:person, user: user)
      create(:affiliation, person: person, organization: organization)
      workshop_log = create(:workshop_log, created_by: user, author: person, organization: organization,
                            workshop: workshop, windows_type: windows_type, workshop_held_on: 1.day.ago)

      get workshop_log_path(workshop_log)

      page = Capybara.string(response.body)
      expect(page).to have_text(organization.name)
      expect(page).not_to have_link(organization.name)
      expect(page).to have_text(user.name)
      expect(page).not_to have_link(user.name, href: person_path(person))
    end

    it "shows the facilitator author credit, not the submitting account, when the creator has no person record" do
      workshop_log = create(:workshop_log, created_by: user, organization: organization,
                            workshop: workshop, windows_type: windows_type, workshop_held_on: 1.day.ago)

      get workshop_log_path(workshop_log)

      page = Capybara.string(response.body)
      expect(page).not_to have_text(user.name)
      expect(page).to have_text(AuthorCreditable::FACILITATOR_AUTHOR_LABEL)
    end

    it "shows the external title in the heading and beside the Workshop label when there is no workshop" do
      workshop_log = create(:workshop_log, created_by: user, organization: organization,
                            workshop: nil, windows_type: windows_type,
                            external_workshop_title: "Community Mural Project", workshop_held_on: 1.day.ago)

      get workshop_log_path(workshop_log)

      page = Capybara.string(response.body)
      expect(page).to have_css("h1", text: "Community Mural Project")
      workshop_div = page.find("span", text: "Workshop:").ancestor("div", match: :first)
      expect(workshop_div).to have_text("Community Mural Project")
    end

    it "shows the workshop name in the heading and both the workshop and external title when both are present" do
      titled_workshop = create(:workshop, :published, title: "Healing Through Art", windows_type: windows_type)
      workshop_log = create(:workshop_log, created_by: user, organization: organization,
                            workshop: titled_workshop, windows_type: windows_type,
                            external_workshop_title: "Guest-led Session", workshop_held_on: 1.day.ago)

      get workshop_log_path(workshop_log)

      page = Capybara.string(response.body)
      expect(page).to have_css("h1", text: "Healing Through Art")
      workshop_div = page.find("span", text: "Workshop:").ancestor("div", match: :first)
      expect(workshop_div).to have_text("Healing Through Art")
      expect(workshop_div).to have_text("Guest-led Session")
    end

    context "as an admin" do
      let(:admin) { create(:user, :admin) }
      before { sign_in admin }

      it "renders the organization as a link and the author credit as an edit-person link" do
        person = create(:person, user: user)
        create(:affiliation, person: person, organization: organization)
        workshop_log = create(:workshop_log, created_by: user, author: person, organization: organization,
                              workshop: workshop, windows_type: windows_type, workshop_held_on: 1.day.ago)

        get workshop_log_path(workshop_log)

        page = Capybara.string(response.body)
        expect(page).to have_link(organization.name, href: organization_path(organization))
        expect(page).to have_link(user.name, href: edit_person_path(person))
      end
    end
  end

  describe "GET /index" do
    it "loads the index page successfully" do
      get workshop_logs_path
      expect(response).to have_http_status(:success)
    end

    it "filters workshop logs by workshop_id" do
      workshop_log = create(:workshop_log, valid_attributes.merge(children_first_time: 999))
      other_workshop = create(:workshop)
      other_log = create(:workshop_log, valid_attributes.merge(workshop_id: other_workshop.id, children_first_time: 111))

      get workshop_logs_path, params: { workshop_id: workshop.id }

      expect(response).to have_http_status(:success)
      expect(response.body).to include("workshop_log_#{workshop_log.id}")
      expect(response.body).not_to include("workshop_log_#{other_log.id}")
    end

    context "colleague workshop log visibility" do
      it "shows workshop logs from colleagues in the same organization" do
        shared_org = create(:organization, name: "Shared Org")
        person = create(:person, user: user)
        create(:affiliation, person: person, organization: shared_org)

        colleague = create(:user)
        colleague_person = create(:person, user: colleague)
        create(:affiliation, person: colleague_person, organization: shared_org)

        colleague_log = create(:workshop_log, valid_attributes.merge(
          created_by_id: colleague.id,
          organization_id: shared_org.id
        ))

        get workshop_logs_path

        expect(response).to have_http_status(:success)
        expect(response.body).to include("workshop_log_#{colleague_log.id}")
      end

      it "does not show workshop logs from unaffiliated organizations" do
        my_org = create(:organization, name: "My Org")
        person = create(:person, user: user)
        create(:affiliation, person: person, organization: my_org)

        other_org = create(:organization, name: "Other Org")
        stranger = create(:user)
        stranger_person = create(:person, user: stranger)
        create(:affiliation, person: stranger_person, organization: other_org)

        stranger_log = create(:workshop_log, valid_attributes.merge(
          created_by_id: stranger.id,
          organization_id: other_org.id
        ))

        get workshop_logs_path

        expect(response).to have_http_status(:success)
        expect(response.body).not_to include("workshop_log_#{stranger_log.id}")
      end
    end

    context "person filtering" do
      it "shows only affiliated colleagues in the person dropdown for non-admin users" do
        shared_org = create(:organization, name: "Shared Org")
        person = create(:person, user: user, first_name: "Current", last_name: "Userface")
        create(:affiliation, person: person, organization: shared_org)

        colleague = create(:user)
        colleague_person = create(:person, user: colleague, first_name: "Colleague", last_name: "Personface")
        create(:affiliation, person: colleague_person, organization: shared_org)

        unaffiliated_org = create(:organization, name: "Unaffiliated Org")
        stranger = create(:user)
        stranger_person = create(:person, user: stranger, first_name: "Stranger", last_name: "Dangerface")
        create(:affiliation, person: stranger_person, organization: unaffiliated_org)

        get workshop_logs_path

        expect(response).to have_http_status(:success)
        expect(response.body).to include("Colleague Personface")
        expect(response.body).not_to include("Stranger Dangerface")
      end

      it "shows all invited people for admin users" do
        admin = create(:user, :admin)
        sign_in admin

        org_a = create(:organization)
        person_a = create(:person, user: create(:user, :invited), first_name: "Alpha", last_name: "Userton")
        create(:affiliation, person: person_a, organization: org_a)

        org_b = create(:organization)
        person_b = create(:person, user: create(:user, :invited), first_name: "Beta", last_name: "Userton")
        create(:affiliation, person: person_b, organization: org_b)

        get workshop_logs_path

        expect(response).to have_http_status(:success)
        expect(response.body).to include("Alpha Userton")
        expect(response.body).to include("Beta Userton")
      end
    end

    context "organization filtering" do
      it "shows only affiliated organizations for non-admin users" do
        person = create(:person, user: user)
        affiliated_org = create(:organization, name: "Affiliated Org")
        unaffiliated_org = create(:organization, name: "Unaffiliated Org")
        create(:affiliation, person: person, organization: affiliated_org)

        get workshop_logs_path

        expect(response).to have_http_status(:success)
        expect(response.body).to include("Affiliated Org")
        expect(response.body).not_to include("Unaffiliated Org")
      end

      it "includes organizations from inactive affiliations for non-admin users" do
        person = create(:person, user: user)
        inactive_org = create(:organization, name: "Inactive Affiliation Org")
        create(:affiliation, person: person, organization: inactive_org, inactive: true)

        get workshop_logs_path

        expect(response).to have_http_status(:success)
        expect(response.body).to include("Inactive Affiliation Org")
      end

      it "shows all organizations for admin users" do
        admin = create(:user, :admin)
        sign_in admin
        org_a = create(:organization, name: "Org Alpha")
        org_b = create(:organization, name: "Org Beta")

        get workshop_logs_path

        expect(response).to have_http_status(:success)
        expect(response.body).to include("Org Alpha")
        expect(response.body).to include("Org Beta")
      end
    end

    # TODO use action policy to filter
    xit "populates workshops dropdown with only workshops from visible logs" do
      visible_workshop = create(:workshop)
      hidden_workshop  = create(:workshop, published: false)
      unassigned_workshop  = create(:workshop)
      unassigned_hidden_workshop  = create(:workshop, published: false)

      create(:workshop_log, workshop: visible_workshop)
      create(:workshop_log, workshop: hidden_workshop)

      get workshop_logs_path

      expect(response).to have_http_status(:success)

      expect(response.body).to include(visible_workshop.name)
      expect(response.body).to include(hidden_workshop.name)
      expect(response.body).not_to include(unassigned_workshop.name)
      expect(response.body).not_to include(unassigned_hidden_workshop.name)
    end
  end

  describe "GET /new" do
    let!(:combined_windows_type) { create(:windows_type, :combined) }
    let!(:form_builder) do
      fb = FormBuilder.create!(windows_type_id: combined_windows_type.id, name: "Combined form")
      fb.forms.create!
      fb
    end

    context "organization filtering" do
      it "shows only affiliated organizations for non-admin users" do
        person = create(:person, user: user)
        affiliated_org = create(:organization, name: "Affiliated Form Org")
        unaffiliated_org = create(:organization, name: "Unaffiliated Form Org")
        create(:affiliation, person: person, organization: affiliated_org)
        create(:affiliation, person: person, organization: create(:organization, name: "Second Affiliated Org"))

        get new_workshop_log_path

        expect(response).to have_http_status(:success)
        expect(response.body).to include("Affiliated Form Org")
        expect(response.body).to include("Second Affiliated Org")
        expect(response.body).not_to include("Unaffiliated Form Org")
      end

      it "shows all organizations for admin users" do
        admin = create(:user, :admin)
        sign_in admin
        org_a = create(:organization, name: "Admin Form Org A")
        org_b = create(:organization, name: "Admin Form Org B")

        get new_workshop_log_path

        expect(response).to have_http_status(:success)
        expect(response.body).to include("Admin Form Org A")
        expect(response.body).to include("Admin Form Org B")
      end
    end

    it "renders one blank quote on first load" do
      get new_workshop_log_path

      expect(response).to have_http_status(:success)
      expect(response.body).to include("workshop_log[quotable_item_quotes_attributes][0][quote_attributes][body]")
    end

    it "adds quotes under the same association the form renders" do
      get new_workshop_log_path

      template = Nokogiri::HTML(response.body).at_css("a.add_fields")["data-association-insertion-template"]
      expect(template).to include("workshop_log[quotable_item_quotes_attributes][new_quotable_item_quotes][quote_attributes][body]")
    end
  end

  describe "POST /create" do
    context "with valid parameters" do
      it "creates a WorkshopLog" do
        expect {
          post workshop_logs_path, params: {
            workshop_log: valid_attributes
          }
        }.to change(WorkshopLog, :count).by(1)

        expect(response).to have_http_status(:redirect)
      end

      it "creates a WorkshopLog with external_workshop_title and no workshop" do
        expect {
          post workshop_logs_path, params: {
            workshop_log: external_title_attributes
          }
        }.to change(WorkshopLog, :count).by(1)

        log = WorkshopLog.last
        expect(log.workshop_id).to be_nil
        expect(log.external_workshop_title).to eq("Community Art Workshop")
        expect(response).to have_http_status(:redirect)
      end

      it "sets the workshop log author to the creator's person" do
        person = create(:person)
        user.update!(person: person)

        post workshop_logs_path, params: { workshop_log: valid_attributes }

        expect(WorkshopLog.last.author).to eq(person)
      end

      it "credits nested quotes to the current user without setting the quote author" do
        post workshop_logs_path, params: {
          workshop_log: valid_attributes.merge(
            quotable_item_quotes_attributes: {
              "0" => {
                quotable_type: "WorkshopLog",
                quote_attributes: { body: "Coming here makes me feel happy!", age: "child" }
              }
            }
          )
        }

        quote = WorkshopLog.last.quotes.last
        expect(quote.created_by).to eq(user)
        expect(quote.author).to be_nil
      end

      it "skips a starter quote left blank" do
        post workshop_logs_path, params: {
          workshop_log: valid_attributes.merge(
            quotable_item_quotes_attributes: {
              "0" => {
                quotable_type: "WorkshopLog", _destroy: "false",
                quote_attributes: { workshop_id: "", body: "", age: "" }
              }
            }
          )
        }

        expect(WorkshopLog.last.quotes).to be_empty
      end

      it "creates admin and submitter notifications and enqueues mail" do
        expect {
          post workshop_logs_path, params: {
            workshop_log: valid_attributes
          }
        }.to change(Notification, :count).by(2)

        workshop_log = WorkshopLog.last
        notifications = Notification.where(noticeable: workshop_log).order(:id)

        admin_notification = notifications.find_by(kind: "workshop_log_submitted_fyi")
        expect(admin_notification.recipient_role).to eq("admin")

        submitter_notification = notifications.find_by(kind: "workshop_log_submitted")
        expect(submitter_notification.recipient_role).to eq("person")
        expect(submitter_notification.recipient_email).to eq(user.email)

        expect(enqueued_jobs.map { |j| j[:job] })
          .to include(NotificationMailerJob)
      end
    end

    context "with invalid parameters" do
      it "does not create a WorkshopLog" do
        expect {
          post workshop_logs_path, params: {
            workshop_log: invalid_attributes
          }
        }.not_to change(WorkshopLog, :count)
      end

      xit "renders an unprocessable response" do
        post workshop_logs_path, params: {
          workshop_log: invalid_attributes
        }
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "keeps added quotes when the form re-renders" do
        combined = create(:windows_type, :combined)
        FormBuilder.create!(windows_type_id: combined.id, name: "Combined form").forms.create!

        post workshop_logs_path, params: {
          workshop_log: valid_attributes.merge(
            workshop_held_on: nil,
            windows_type_id: combined.id,
            quotable_item_quotes_attributes: {
              "0" => { quotable_type: "WorkshopLog", quote_attributes: { body: "First quote" } },
              "1712345678901" => { quotable_type: "WorkshopLog", quote_attributes: { body: "Added quote" } }
            }
          )
        }

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.body).to include("First quote")
        expect(response.body).to include("Added quote")
      end
    end
  end

  describe "PATCH /update" do
    let!(:combined_windows_type) { create(:windows_type, :combined) }
    let!(:form_builder) do
      fb = FormBuilder.create!(windows_type_id: combined_windows_type.id, name: "Combined form")
      fb.forms.create!
      fb
    end
    let(:submitter) { create(:user, person: create(:person)) }
    let(:workshop_log) do
      create(:workshop_log, created_by: submitter, organization: organization,
                            workshop: workshop, windows_type: combined_windows_type, workshop_held_on: 1.day.ago)
    end

    context "as an admin" do
      let(:admin) { create(:user, :admin) }
      before { sign_in admin }

      it "does not overwrite the original submitter when an admin edits the log" do
        patch workshop_log_path(workshop_log), params: {
          workshop_log: valid_attributes.merge(adults_ongoing: 9)
        }

        expect(workshop_log.reload.created_by).to eq(submitter)
        expect(workshop_log.adults_ongoing).to eq(9)
      end

      it "reassigns the credited author to the chosen person" do
        new_author = create(:person)

        patch workshop_log_path(workshop_log), params: {
          workshop_log: valid_attributes.merge(author_id: new_author.id)
        }

        expect(workshop_log.reload.author).to eq(new_author)
      end

      it "does not save a quote whose text was cleared" do
        quote = create(:quote, body: "Coming here makes me feel happy!")
        qiq = create(:quotable_item_quote, quote: quote, quotable: workshop_log)

        patch workshop_log_path(workshop_log), params: {
          workshop_log: valid_attributes.merge(
            windows_type_id: combined_windows_type.id,
            quotable_item_quotes_attributes: {
              "0" => { id: qiq.id, quote_attributes: { id: quote.id, body: "" } }
            }
          )
        }

        expect(response).to have_http_status(:unprocessable_content)
        expect(quote.reload.body).to eq("Coming here makes me feel happy!")
      end

      it "renders the author picker on the edit form" do
        get edit_workshop_log_path(workshop_log)

        expect(response.body).to include("workshop_log[author_id]")
      end
    end

    context "as the owner" do
      before { sign_in submitter }

      it "does not render the author picker on the edit form" do
        get edit_workshop_log_path(workshop_log)

        expect(response.body).not_to include("workshop_log[author_id]")
      end
    end
  end

  describe "DELETE /destroy" do
    it "destroys the workshop log and redirects to index" do
      workshop_log = create(:workshop_log, valid_attributes)

      expect {
        delete workshop_log_path(workshop_log)
      }.to change(WorkshopLog, :count).by(-1)

      expect(response).to redirect_to(workshop_logs_path)
    end

    it "preserves created_by_id param in redirect when present" do
      workshop_log = create(:workshop_log, valid_attributes)

      delete workshop_log_path(workshop_log), params: { created_by_id: user.id }

      expect(response).to redirect_to(workshop_logs_path(created_by_id: user.id))
    end

    it "does not allow destroying another user's workshop log" do
      other_user = create(:user)
      workshop_log = create(:workshop_log, valid_attributes.merge(created_by_id: other_user.id))

      expect {
        delete workshop_log_path(workshop_log)
      }.not_to change(WorkshopLog, :count)
    end

    it "allows admin to destroy any workshop log" do
      admin = create(:user, :admin)
      sign_in admin
      workshop_log = create(:workshop_log, valid_attributes)

      expect {
        delete workshop_log_path(workshop_log)
      }.to change(WorkshopLog, :count).by(-1)

      expect(response).to redirect_to(workshop_logs_path)
    end
  end
end
