require "rails_helper"

RSpec.describe "Admin::Settings", type: :request do
  let(:admin) { create(:user, :admin) }

  describe "GET edit" do
    it "renders for an admin before any row exists" do
      sign_in admin

      get admin_settings_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("App settings")
    end

    it "counts the featured stories each audience can see on the portal home" do
      create_list(:story, 2, :published, :featured)
      create(:story, :published, :publicly_visible, :publicly_featured)
      sign_in admin

      get admin_settings_path

      expect(response.body).to include("2 stories featured for them")
      expect(response.body).to include("1 story publicly featured")
    end

    it "names what the chosen organization supplies" do
      organization = create(:organization, name: "Portal Runner", tax_id: "12-3456789")
      Setting.create!(organization: organization)
      sign_in admin

      get admin_settings_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Portal Runner")
      expect(response.body).to include("12-3456789")
    end

    it "offers the app organization's addresses to choose from" do
      organization = create(:organization, name: "Portal Runner")
      create(:address, addressable: organization, street_address: "100 Main St",
                       city: "Anytown", state: "CA", zip_code: "90001")
      Setting.create!(organization: organization)
      sign_in admin

      get admin_settings_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Return address")
      expect(response.body).to include("100 Main St")
    end

    it "prompts for an address it has none for, and preselects the one it has" do
      organization = create(:organization)
      chosen = create(:address, addressable: organization, street_address: "100 Main St")
      create(:address, addressable: organization, street_address: "200 Other Rd")
      Setting.create!(organization: organization, return_address: chosen)
      sign_in admin

      get admin_settings_path

      doc = Nokogiri::HTML(response.body)
      return_options = doc.at_css("select[name='setting[return_address_id]']").css("option")
      remittance_options = doc.at_css("select[name='setting[remittance_address_id]']").css("option")
      expect(return_options.map(&:text).grep(/Choose an address/)).to be_empty
      expect(return_options.find { |option| option["selected"] }.text).to include("100 Main St")
      expect(remittance_options.first.text).to eq("Choose an address")
      expect(remittance_options.none? { |option| option["selected"] }).to be(true)
    end

    it "offers the named CE administrator as the picker's current choice" do
      administrator = create(:person, first_name: "Robin", last_name: "Signer")
      Setting.create!(ce_administrator: administrator)
      sign_in admin

      get admin_settings_path

      options = Nokogiri::HTML(response.body).at_css("select[name='setting[ce_administrator_id]']").css("option")
      expect(options.find { |option| option["selected"] }.text).to include("Robin Signer")
    end

    it "offers the chosen import user as the picker's current choice" do
      Setting.create!(import_user: create(:user, email: "imports@example.com"))
      sign_in admin

      get admin_settings_path

      options = Nokogiri::HTML(response.body).at_css("select[name='setting[import_user_id]']").css("option")
      expect(options.find { |option| option["selected"] }.text).to include("imports@example.com")
    end

    it "offers the chosen participant stand-in as the picker's current choice" do
      Setting.create!(participant_credit_person: create(:person, first_name: "AWBW", last_name: "Participant"))
      sign_in admin

      get admin_settings_path

      options = Nokogiri::HTML(response.body).at_css("select[name='setting[participant_credit_person_id]']").css("option")
      expect(options.find { |option| option["selected"] }.text).to include("AWBW Participant")
    end

    it "offers the chosen external payer as the picker's current choice" do
      Setting.create!(external_payer_person: create(:person, first_name: "External", last_name: "Payer"))
      sign_in admin

      get admin_settings_path

      options = Nokogiri::HTML(response.body).at_css("select[name='setting[external_payer_person_id]']").css("option")
      expect(options.find { |option| option["selected"] }.text).to include("External Payer")
    end

    it "offers each chosen shared record as its picker's current choice" do
      Setting.create!(trainings_person: create(:person, first_name: "AWBW", last_name: "Trainings"))
      sign_in admin

      get admin_settings_path

      options = Nokogiri::HTML(response.body).at_css("select[name='setting[trainings_person_id]']").css("option")
      expect(options.find { |option| option["selected"] }.text).to include("AWBW Trainings")
    end

    it "says which record's email a mailbox is using" do
      Setting.create!(info_email_person: create(:person, email: "programs@awbw.test"))
      sign_in admin

      get admin_settings_path

      expect(response.body).to include("Using programs@awbw.test, the record&#39;s email")
    end

    it "links the deployed build to what's merged on GitHub since" do
      allow(ENV).to receive(:[]).and_call_original
      allow(ENV).to receive(:[]).with("GIT_SHA").and_return("a1b2c3d4e5f6")
      sign_in admin

      get admin_settings_path

      expect(response.body).to include("build a1b2c3d")
      expect(response.body).to include("/rubyforgood/awbw/compare/a1b2c3d4e5f6...main")
    end

    it "shows no build link when the deployed commit is unknown" do
      allow(ENV).to receive(:[]).and_call_original
      allow(ENV).to receive(:[]).with("GIT_SHA").and_return(nil)
      sign_in admin

      get admin_settings_path

      expect(response.body).not_to include("/compare/")
    end

    it "searches every login for the import user, inactive ones included" do
      sign_in admin

      get admin_settings_path

      picker = Nokogiri::HTML(response.body).at_css("select[name='setting[import_user_id]']")
      expect(picker["data-remote-select-model-value"]).to eq(SearchController::USER_ANY_STATUS_MODEL)
    end

    it "links to the CE certificate backgrounds with a way back" do
      sign_in admin

      get admin_settings_path

      expect(response.body).to include(admin_resource_roles_path(return_to: "settings", anchor: "ce_frame"))
      expect(response.body).to include('id="ce_certificates"')
    end

    it "is denied to a non-admin" do
      sign_in create(:user)

      get admin_settings_path

      expect(response).not_to have_http_status(:ok)
    end
  end

  describe "PATCH update" do
    before { sign_in admin }

    it "saves how many featured stories the portal home shows" do
      patch admin_settings_path, params: { setting: { home_featured_stories_limit: "4" } }

      expect(response).to have_http_status(:see_other)
      expect(Setting.home_featured_stories_limit).to eq(4)
    end

    it "creates the row on first save" do
      organization = create(:organization)

      patch admin_settings_path, params: { setting: { organization_id: organization.id, invoice_prefix: "AWBW" } }

      expect(response).to redirect_to(admin_settings_path)
      expect(response).to have_http_status(:see_other)
      expect(Setting.count).to eq(1)
      expect(Setting.app_organization).to eq(organization)
      expect(Setting.invoice_prefix).to eq("AWBW")
    end

    it "points the row at the chosen return and remittance addresses" do
      organization = create(:organization)
      Setting.create!(organization: organization)
      return_address = create(:address, addressable: organization)
      remittance_address = create(:address, addressable: organization)

      patch admin_settings_path, params: { setting: { return_address_id: return_address.id,
                                                       remittance_address_id: remittance_address.id } }

      expect(response).to have_http_status(:see_other)
      expect(Setting.current.return_address).to eq(return_address)
      expect(Setting.current.remittance_address).to eq(remittance_address)
    end

    it "names who signs CE certificates" do
      administrator = create(:person)

      patch admin_settings_path, params: { setting: { ce_administrator_id: administrator.id } }

      expect(response).to have_http_status(:see_other)
      expect(Setting.ce_administrator).to eq(administrator)
    end

    it "names who an import credits when its source names no one" do
      user = create(:user)

      patch admin_settings_path, params: { setting: { import_user_id: user.id } }

      expect(response).to have_http_status(:see_other)
      expect(Setting.import_user).to eq(user)
    end

    it "names the participant stand-in whose bylines never link" do
      person = create(:person)

      patch admin_settings_path, params: { setting: { participant_credit_person_id: person.id } }

      expect(response).to have_http_status(:see_other)
      expect(Setting.participant_credit_person_id).to eq(person.id)
    end

    it "saves the shared records" do
      programs, trainings, facilitator, staff = create_list(:person, 4)

      patch admin_settings_path, params: { setting: { programs_person_id: programs.id, trainings_person_id: trainings.id,
                                                      facilitator_person_id: facilitator.id, staff_person_id: staff.id } }

      expect(response).to have_http_status(:see_other)
      expect(Setting.locked_person_ids).to contain_exactly(programs.id, trainings.id, facilitator.id, staff.id)
    end

    it "saves who on-demand registrants should contact" do
      person = create(:person)

      patch admin_settings_path, params: { setting: { on_demand_contact_person_id: person.id } }

      expect(response).to have_http_status(:see_other)
      expect(Setting.on_demand_contact).to eq(person)
    end

    it "points each mailbox at a record" do
      contact, no_reply, reply_to = create_list(:person, 3)

      patch admin_settings_path, params: { setting: { info_email_person_id: contact.id, no_reply_email_person_id: no_reply.id,
                                                      reply_to_email_person_id: reply_to.id } }

      expect(Setting.info_email).to eq(contact.email)
      expect(Setting.no_reply_email).to eq(no_reply.email)
      expect(Setting.reply_to_email).to eq(reply_to.email)
    end

    it "saves the attention line shown on the contact page" do
      patch admin_settings_path, params: { setting: { contact_attention: "Front Desk, Operations" } }

      expect(response).to redirect_to(admin_settings_path)
      expect(Setting.contact_attention).to eq("Front Desk, Operations")
    end

    it "names who unmatched payments are recorded against" do
      person = create(:person)

      patch admin_settings_path, params: { setting: { external_payer_person_id: person.id } }

      expect(Setting.external_payer_person_id).to eq(person.id)
    end

    it "re-renders with errors on a malformed email" do
      patch admin_settings_path, params: { setting: { info_email: "nope" } }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(Setting.count).to eq(0)
    end
  end
end
