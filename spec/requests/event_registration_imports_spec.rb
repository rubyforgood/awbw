require "rails_helper"

RSpec.describe "Event registration imports", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:regular_user) { create(:user) }
  let(:event) { create(:event) }

  before do
    create(:organization, name: "Sample Org")
    form = create(:form, name: "Registration form")
    create(:event_form, event: event, form: form, role: "registration")
    %w[first_name last_name primary_email organization_name].each do |identifier|
      create(:form_field, form: form, field_identifier: identifier)
    end
  end

  let(:csv) { fixture_file_upload("spec/fixtures/files/event_registrants_import.csv", "text/csv") }

  def signed_blob
    ActiveStorage::Blob.create_and_upload!(
      io: Rails.root.join("spec/fixtures/files/event_registrants_import.csv").open,
      filename: "event_registrants_import.csv",
      content_type: "text/csv"
    ).signed_id
  end

  describe "GET /event_registrations/import/new" do
    it "renders the upload form for admins" do
      sign_in admin
      get new_event_registration_import_path

      expect(response).to be_successful
      expect(response.body).to include("Import registrants")
    end

    it "points the back link at admin home when opened from there" do
      sign_in admin
      get new_event_registration_import_path(return_to: "admin_home")

      expect(response.body).to include("← Admin home", %(href="#{admin_path}"))
    end

    it "offers the CSV template for download" do
      sign_in admin
      get template_event_registration_import_path(format: :csv)

      expect(response).to have_http_status(:ok)
      expect(response.headers["Content-Disposition"]).to include("event-registrants-import-template.csv")
      expect(response.body.lines.first).to start_with("FileMakerCode,FirstName,LastName,EMail")
    end

    it "keeps the template admin-only" do
      sign_in regular_user
      get template_event_registration_import_path(format: :csv)

      expect(response).not_to have_http_status(:ok)
    end

    it "links to the template from the upload page" do
      sign_in admin
      get new_event_registration_import_path

      expect(response.body).to include("Download the CSV template")
    end

    it "redirects non-admins" do
      sign_in regular_user
      get new_event_registration_import_path

      expect(response).to redirect_to(root_path)
    end
  end

  describe "POST /event_registrations/import" do
    before { sign_in admin }

    it "renders a preview without writing anything" do
      expect {
        post event_registration_import_path, params: { event_id: event.id, file: csv }
      }.not_to change(Person, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("Preview import")
    end

    it "previews the extended columns: matches, placeholders, a kept status, and warnings" do
      person = create(:person, first_name: "Lee", last_name: "Placeholder", email: "lee@example.org")
      create(:event_registration, event: event, registrant: person, status: "no_show")
      extended = fixture_file_upload("spec/fixtures/files/event_registrants_import_extended.csv", "text/csv")

      post event_registration_import_path, params: { event_id: event.id, file: extended }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("Link: Sample Org", "typed “Sample Org Inc.”")
      expect(response.body).to include("as 1@example.com", "Add as no show")
      expect(response.body).to include("Keeping no show — sheet said cancelled")
      expect(response.body).to include("Unknown sector “Astronomy”", "FavoriteColor")
      expect(response.body).to include("scholarship")
    end

    it "re-renders the form when no event is chosen" do
      post event_registration_import_path, params: { file: csv }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("Choose an event")
    end

    it "re-renders the form when no file is chosen" do
      post event_registration_import_path, params: { event_id: event.id }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("Choose a CSV file")
    end

    it "blocks an event with no registration form" do
      formless = create(:event)
      post event_registration_import_path, params: { event_id: formless.id, file: csv }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("no registration form")
    end

    it "is forbidden for non-admins" do
      sign_in regular_user
      post event_registration_import_path, params: { event_id: event.id, file: csv }

      expect(response).to redirect_to(root_path)
    end
  end

  describe "address values the dropdowns don't offer" do
    before { sign_in admin }

    let(:sheet) do
      "FirstName,LastName,EMail,Organization,Street,City,State,Zip,Country\n" \
        "Pat,Example,pat@example.org,Sample Org,1 Main St,Kenmore,Kenmore,98028,Narnia\n"
    end

    it "lists them on the preview" do
      file = Rack::Test::UploadedFile.new(StringIO.new(sheet), "text/csv", original_filename: "registrants.csv")

      post event_registration_import_path, params: { event_id: event.id, file: }

      expect(response.body).to include("Address values the dropdowns don't offer")
      expect(response.body).to include("Country (left blank): “Narnia”", "State (kept as typed): “Kenmore”")
    end

    it "counts them in the notice after importing" do
      blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(sheet), filename: "registrants.csv", content_type: "text/csv")

      post confirm_event_registration_import_path, params: { signed_id: blob.signed_id, event_id: event.id }

      expect(flash[:notice]).to include("2 address values the dropdowns don't offer (country left blank, state kept)")
    end
  end

  describe "POST /event_registrations/import/confirm" do
    before { sign_in admin }

    it "creates attended registrations and redirects with a notice" do
      expect {
        post confirm_event_registration_import_path,
             params: { signed_id: signed_blob, event_id: event.id }
      }.to change(Person, :count).by(3).and change { event.event_registrations.count }.by(3)

      expect(event.event_registrations.pluck(:status).uniq).to eq([ "attended" ])
      expect(response).to redirect_to(registrants_event_path(event))
      expect(flash[:notice]).to match(/3 registrations created/)
    end

    it "records the payments and comping discounts carried on the sheet" do
      expect {
        post confirm_event_registration_import_path,
             params: { signed_id: signed_blob, event_id: event.id }
      }.to change(Payment, :count).by(2)
        .and change(Discount, :count).by(1)
        .and change(Allocation, :count).by(3)

      expect(flash[:notice]).to match(/2 payments/)
    end

    describe "scholarship grants" do
      let(:grant) { create(:grant, name: "Healing Fund") }

      def scholarship_blob
        csv = "FirstName,LastName,EMail,Scholarship\nPat,Example,pat@example.org,5.00\n"
        ActiveStorage::Blob.create_and_upload!(io: StringIO.new(csv), filename: "grants.csv", content_type: "text/csv").signed_id
      end

      it "offers a grant picker on each scholarship row of the preview" do
        grant
        file = Tempfile.new([ "grants", ".csv" ])
        file.write("FirstName,LastName,EMail,Scholarship\nPat,Example,pat@example.org,5.00\n")
        file.close
        post event_registration_import_path, params: { event_id: event.id, file: Rack::Test::UploadedFile.new(file.path, "text/csv") }

        expect(response.body).to include('name="scholarship_grants[1]"', "Healing Fund", "1 scholarship still needs a grant")
      end

      it "records the scholarship from the grant picked for its row" do
        post confirm_event_registration_import_path,
             params: { signed_id: scholarship_blob, event_id: event.id, scholarship_grants: { "1" => grant.grant_periods.first.id } }

        expect(Scholarship.sole.grant).to eq(grant)
        expect(response).to redirect_to(registrants_event_path(event))
      end

      it "returns to the preview, importing nothing, while a scholarship has no grant" do
        expect {
          post confirm_event_registration_import_path, params: { signed_id: scholarship_blob, event_id: event.id }
        }.not_to change(EventRegistration, :count)

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.body).to include("Nothing was imported yet", 'name="scholarship_grants[1]"')
      end
    end

    it "redirects with an alert when the upload is gone" do
      post confirm_event_registration_import_path,
           params: { signed_id: "bogus", event_id: event.id }

      expect(response).to redirect_to(new_event_registration_import_path)
      expect(flash[:alert]).to match(/no longer available/i)
    end

    it "is forbidden for non-admins" do
      sign_in regular_user
      post confirm_event_registration_import_path,
           params: { signed_id: signed_blob, event_id: event.id }

      expect(response).to redirect_to(root_path)
    end
  end
end
