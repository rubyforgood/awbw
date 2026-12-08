require "rails_helper"

RSpec.describe "/grants", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:organization) { create(:organization) }

  let(:valid_attributes) do
    {
      name: "Healing Arts Grant",
      funder_sgid: organization.to_signed_global_id.to_s,
      eligibility_criteria: "Must be a facilitator",
      tasks: "Submit application",
      grant_periods_attributes: { "0" => { amount_dollars: "5000", starts_on: "2026-01-01", ends_on: "2026-12-31", funds_allocation_deadline: "2026-12-31" } }
    }
  end

  let(:invalid_attributes) do
    { name: "", funder_sgid: "", grant_periods_attributes: { "0" => { amount_dollars: "1000" } } }
  end

  describe "authorization" do
    it "redirects non-admins away from the index" do
      sign_in create(:user)
      get grants_url
      expect(response).to redirect_to(root_path)
    end
  end

  context "as an admin" do
    before { sign_in admin }

    describe "GET /index" do
      # The grant rows load inside the grants_results turbo frame, so row-level
      # assertions issue the frame request (Turbo-Frame header) the browser sends.
      let(:frame_headers) { { "Turbo-Frame" => "grants_results" } }

      it "renders a successful response" do
        create(:grant)
        get grants_url
        expect(response).to be_successful
      end

      it "lists grants with money left first, then the rest, each A–Z" do
        create(:grant, name: "Zeta Fund")
        create(:grant, name: "alpha Fund")
        create(:grant, name: "Awarded Fund", amount_cents: 0)
        create(:grant, name: "Beta Spent", amount_cents: 0)

        get grants_url, headers: frame_headers

        order = [ "alpha Fund", "Zeta Fund", "Awarded Fund", "Beta Spent" ].map { |name| response.body.index(name) }
        expect(order).to eq(order.sort)
      end

      it "lists 50 grants per page" do
        create_list(:grant, 51)

        get grants_url, headers: frame_headers

        expect(response.body.scan(%r{href="/grants/\d+"}).uniq.size).to eq(50)
      end

      it "shows a back link to the scholarship when opened from one" do
        scholarship = create(:scholarship)
        get grants_url(from_scholarship: scholarship.id)
        expect(response.body).to include(edit_scholarship_path(scholarship))
        expect(response.body).to include("Scholarship")
      end

      it "renders each grant as one card linking to the grant, with its funder" do
        grant = create(:grant)
        get grants_url, headers: frame_headers
        expect(response.body).to include(grant_path(grant), grant.funder_name)
        expect(response.body).not_to include(edit_grant_path(grant))
      end

      it "sorts grants without a deadline to the top or bottom across every page" do
        12.times { |i| create(:grant, name: "Dated #{i}", funds_allocation_deadline: Date.new(2030, 1, 1) + i.days) }
        create(:grant, name: "Undated grant", funds_allocation_deadline: nil)

        get grants_url(sort: "deadline", direction: "asc", number_of_items_per_page: 12), headers: frame_headers
        expect(response.body).to include("Undated grant", "Dated 0")
        expect(response.body).not_to include("Dated 11")

        get grants_url(sort: "deadline", direction: "desc", number_of_items_per_page: 12), headers: frame_headers
        expect(response.body).to include("Dated 11")
        expect(response.body).not_to include("Undated grant")
      end

      it "sorts by every column header" do
        create(:scholarship, grant: create(:grant, name: "Sorted grant"))

        GrantsController::SORTS.each_key do |sort|
          get grants_url(sort:, direction: "asc"), headers: frame_headers
          expect(response).to have_http_status(:ok)
          expect(response.body).to include("Sorted grant", CGI.escapeHTML(grants_path(sort:, direction: "desc")))
        end
      end

      it "filters by funds remaining" do
        available = create(:grant, name: "Has funds", amount_cents: 100_000)
        issued = create(:grant, name: "All issued", amount_cents: 30_000)
        create(:scholarship, grant: issued, amount_cents: 30_000)

        get grants_url(funds: "available"), headers: frame_headers
        expect(response.body).to include("Has funds")
        expect(response.body).not_to include("All issued")

        get grants_url(funds: "none"), headers: frame_headers
        expect(response.body).to include("All issued")
        expect(response.body).not_to include("Has funds")
      end

      it "filters by funder type" do
        org_grant = create(:grant, name: "Org grant", funder: create(:organization))
        person_grant = create(:grant, name: "Person grant", funder: create(:person))

        get grants_url(funder_type: "Organization"), headers: frame_headers
        expect(response.body).to include("Org grant")
        expect(response.body).not_to include("Person grant")

        get grants_url(funder_type: "Person"), headers: frame_headers
        expect(response.body).to include("Person grant")
        expect(response.body).not_to include("Org grant")
      end

      it "filters by legacy scholarship (planned giving)" do
        legacy = create(:grant, :planned_giving, name: "Legacy fund")
        ordinary = create(:grant, name: "Ordinary fund")

        get grants_url(planned_giving: "yes"), headers: frame_headers
        expect(response.body).to include("Legacy fund")
        expect(response.body).not_to include("Ordinary fund")

        get grants_url(planned_giving: "no"), headers: frame_headers
        expect(response.body).to include("Ordinary fund")
        expect(response.body).not_to include("Legacy fund")
      end

      it "filters by grant name" do
        create(:grant, name: "Healing Arts Fund")
        create(:grant, name: "Music Therapy Grant")

        get grants_url(name: "healing"), headers: frame_headers
        expect(response.body).to include("Healing Arts Fund")
        expect(response.body).not_to include("Music Therapy Grant")
      end

      it "filters by funder name across organizations and people" do
        org_grant = create(:grant, name: "Org-funded", funder: create(:organization, name: "Acme Foundation"))
        person_grant = create(:grant, name: "Person-funded", funder: create(:person, first_name: "Jane", last_name: "Funder"))
        create(:grant, name: "Other grant", funder: create(:organization, name: "Unrelated Inc"))

        get grants_url(funder_name: "acme"), headers: frame_headers
        expect(response.body).to include("Org-funded")
        expect(response.body).not_to include("Other grant")

        get grants_url(funder_name: "jane funder"), headers: frame_headers
        expect(response.body).to include("Person-funded")
        expect(response.body).not_to include("Other grant")
      end

      it "filters by a funder's legal first name" do
        create(:grant, name: "Legal-funded",
          funder: create(:person, first_name: "Bob", legal_first_name: "Robert", last_name: "Funder"))
        create(:grant, name: "Other grant", funder: create(:organization, name: "Unrelated Inc"))

        get grants_url(funder_name: "robert funder"), headers: frame_headers
        expect(response.body).to include("Legal-funded")
        expect(response.body).not_to include("Other grant")
      end

      it "filters by task completion" do
        all_done = create(:grant, name: "All done")
        create(:scholarship, grant: all_done, tasks_completed: true)
        outstanding = create(:grant, name: "Has outstanding")
        create(:scholarship, grant: outstanding, tasks_completed: false)

        get grants_url(tasks: "completed"), headers: frame_headers
        expect(response.body).to include("All done")
        expect(response.body).not_to include("Has outstanding")

        get grants_url(tasks: "outstanding"), headers: frame_headers
        expect(response.body).to include("Has outstanding")
        expect(response.body).not_to include("All done")
      end

      it "filters by sector and category tags for the taggings deep link" do
        sector = create(:sector, :published, name: "Homelessness")
        category = create(:category, :published, name: "Ages 10-13")
        tagged = create(:grant, name: "Tagged grant", sectors: [ sector ], categories: [ category ])
        create(:grant, name: "Untagged grant")

        get grants_url(sector_names_all: sector.name), headers: frame_headers
        expect(response.body).to include("Tagged grant")
        expect(response.body).not_to include("Untagged grant")

        get grants_url(category_names_all: category.name), headers: frame_headers
        expect(response.body).to include("Tagged grant")
        expect(response.body).not_to include("Untagged grant")
      end

      it "scopes to a single funder via funder_id and names it in the banner" do
        funder = create(:person, first_name: "Dana", last_name: "Funder")
        create(:grant, name: "Dana Fund", funder: funder)
        create(:grant, name: "Other Fund", funder: create(:organization, name: "Big Org"))

        # Banner renders on the full page (funder resolved in the non-frame branch).
        get grants_url(funder_id: funder.id, funder_type: "Person")
        expect(response.body).to include("Filtered to")
        expect(response.body).to include("Dana Funder")

        # Rows are scoped to that funder inside the results frame.
        get grants_url(funder_id: funder.id, funder_type: "Person"), headers: frame_headers
        expect(response.body).to include("Dana Fund")
        expect(response.body).not_to include("Other Fund")
      end
    end

    describe "GET /show" do
      it "renders a successful response" do
        get grant_url(create(:grant))
        expect(response).to be_successful
      end

      it "links each period's FileMaker code to the archive" do
        FmFunding.create!(fm_id: "F1581")
        grant = create(:grant)
        grant.grant_periods.first.update!(filemaker_code: "F1581")

        get grant_url(grant)

        expect(response.body).to include(fm_archive_path("F1581", table: "fundings"))
      end

      it "shows an uploaded primary photo" do
        grant = create(:grant)
        grant.create_primary_asset!.file.attach(
          io: File.open(Rails.root.join("spec/fixtures/files/sample.png")),
          filename: "sample.png",
          content_type: "image/png"
        )

        get grant_url(grant)
        expect(response).to be_successful
        expect(response.body).to include("sample")
      end

      it "shows the grant's sector and category tags" do
        sector = create(:sector, :published, name: "Domestic Violence")
        category = create(:category, :published, name: "Ages 6-9")
        grant = create(:grant, sectors: [ sector ], categories: [ category ])

        get grant_url(grant)
        expect(response.body).to include("Domestic Violence")
        expect(response.body).to include("Ages 6-9")
      end
    end

    describe "GET /new" do
      it "renders a successful response" do
        get new_grant_url
        expect(response).to be_successful
      end
    end

    describe "GET /show from the grant periods list" do
      it "returns to the periods list filtered to the grant" do
        grant = create(:grant)
        get grant_url(grant, return_to: "grant_periods")
        expect(response.body).to match(%r{href="#{Regexp.escape(grant_periods_path(grant_id: grant.id))}"[^>]*>\s*<i class="fa-solid fa-arrow-left text-xs"></i> Grant periods})
      end
    end

    describe "GET /show scholarships by period" do
      it "lists each period's scholarships under it" do
        grant = create(:grant, funds_received_on: Date.new(2025, 1, 5))
        older = grant.grant_periods.sole
        newer = create(:grant_period, grant:, funds_received_on: Date.new(2026, 1, 5))
        create(:scholarship, grant_period: newer, recipient: create(:person, first_name: "Newer", last_name: "Recipient"))
        create(:scholarship, grant_period: older, recipient: create(:person, first_name: "Older", last_name: "Recipient"))

        get grant_url(grant)

        body = response.body
        older_section = body.index(%(id="grant_period_#{older.id}"))
        expect(body.index("Newer Recipient")).to be < older_section
        expect(body.index("Older Recipient")).to be > older_section
        expect(body).to include(new_scholarship_path(grant_period_id: newer.id, return_to: "grant_show").gsub("&", "&amp;"))
      end
    end

    describe "GET /show grant periods" do
      it "lists the grant's periods and links to add the next one" do
        grant = create(:grant, funds_received_on: Date.new(2026, 1, 10))
        get grant_url(grant)
        expect(response.body).to include("Grant periods", "2026", new_grant_grant_period_path(grant))
      end
    end

    describe "GET /edit" do
      it "links to the grant's periods list" do
        grant = create(:grant)
        get edit_grant_url(grant)
        expect(response.body).to include(ERB::Util.html_escape(grant_periods_path(grant_id: grant.id, return_to: "grant_edit")))
      end

      it "has an eyebrow back to the grant page" do
        grant = create(:grant)
        get edit_grant_url(grant)
        expect(response.body).to match(%r{href="#{Regexp.escape(grant_path(grant))}"[^>]*>\s*<i class="fa-solid fa-arrow-left text-xs"></i> #{grant.name}})
      end

      it "renders a successful response" do
        get edit_grant_url(create(:grant))
        expect(response).to be_successful
      end

      it "renders the combined comments and communications section" do
        get edit_grant_url(create(:grant))
        expect(response.body).to include("Comments &amp; communications")
        expect(response.body).to include("Add comment")
        expect(response.body).to include("Add communication")
      end
    end

    describe "POST /create" do
      context "with valid parameters" do
        it "creates a new Grant attributed to the current user" do
          expect {
            post grants_url, params: { grant: valid_attributes }
          }.to change(Grant, :count).by(1)

          grant = Grant.last
          expect(grant.funder).to eq(organization)
          expect(grant.amount_cents).to eq(500_000)
          expect(grant.created_by).to eq(admin)
          period = grant.grant_periods.sole
          expect(period.funds_allocation_deadline).to eq(Date.new(2026, 12, 31))
          expect(period.eligibility_criteria).to eq("Must be a facilitator")
        end

        it "redirects to the created grant" do
          post grants_url, params: { grant: valid_attributes }
          expect(response).to redirect_to(grant_url(Grant.last))
        end

        it "attaches an uploaded primary photo" do
          expect {
            post grants_url, params: {
              grant: valid_attributes.merge(
                primary_asset_attributes: {
                  file: fixture_file_upload("spec/fixtures/files/sample.png", "image/png")
                }
              )
            }
          }.to change(Grant, :count).by(1)

          expect(Grant.last.primary_asset.file).to be_attached
        end

        it "flags the grant as planned giving when checked" do
          post grants_url, params: { grant: valid_attributes.merge(planned_giving: "1") }

          expect(Grant.last).to be_planned_giving
        end

        it "flags the grant as in memoriam when checked" do
          post grants_url, params: { grant: valid_attributes.merge(planned_giving: "1", in_memoriam: "1") }

          expect(Grant.last).to be_in_memoriam
        end

        it "attaches the selected sectors and categories" do
          sector = create(:sector, :published)
          category = create(:category, :published)

          post grants_url, params: {
            grant: valid_attributes.merge(sector_ids: [ sector.id ], category_ids: [ category.id ])
          }

          grant = Grant.last
          expect(grant.sectors).to contain_exactly(sector)
          expect(grant.categories).to contain_exactly(category)
        end
      end

      context "with invalid parameters" do
        it "does not create a new Grant" do
          expect {
            post grants_url, params: { grant: invalid_attributes }
          }.not_to change(Grant, :count)
        end

        it "renders a 422 response" do
          post grants_url, params: { grant: invalid_attributes }
          expect(response).to have_http_status(:unprocessable_content)
        end

        it "asks for the first period's dates" do
          attributes = valid_attributes.merge(grant_periods_attributes: { "0" => { amount_dollars: "5000" } })
          expect { post grants_url, params: { grant: attributes } }.not_to change(Grant, :count)
          expect(response.body).to include("Period starts can&#39;t be blank")
        end

        it "surfaces the missing-funder error on the funder field, not just the summary" do
          post grants_url, params: { grant: invalid_attributes }

          # simple_form wraps the funder_sgid input with the error class when the
          # attribute has an error, so the message renders inline on the field.
          expect(response.body).to include("Funder must be selected")
          expect(response.body).to include("must be selected")
        end
      end
    end

    describe "PATCH /update" do
      it "holds a name with a year in it until it's confirmed" do
        grant = create(:grant, name: "Annual Fund")

        patch grant_url(grant), params: { grant: { name: "Annual Fund 2027" } }
        expect(response).to have_http_status(:unprocessable_content)
        expect(response.body).to include("has a year in it", 'name="year_in_name_confirmed"', "data-turbo-confirm")
        expect(grant.reload.name).to eq("Annual Fund")

        patch grant_url(grant), params: { grant: { name: "Annual Fund 2027" }, year_in_name_confirmed: "1" }
        expect(grant.reload.name).to eq("Annual Fund 2027")
      end

      it "updates the requested grant" do
        grant = create(:grant)
        patch grant_url(grant), params: { grant: valid_attributes.merge(name: "Renamed Grant") }
        expect(grant.reload.name).to eq("Renamed Grant")
        expect(response).to redirect_to(grant_url(grant))
      end

      it "renders a 422 response with invalid parameters" do
        grant = create(:grant)
        patch grant_url(grant), params: { grant: invalid_attributes }
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "replaces the grant's sectors and categories" do
        old_sector = create(:sector, :published)
        grant = create(:grant, sectors: [ old_sector ])
        new_sector = create(:sector, :published)
        category = create(:category, :published)

        patch grant_url(grant), params: {
          grant: valid_attributes.merge(sector_ids: [ new_sector.id ], category_ids: [ category.id ])
        }

        expect(grant.reload.sectors).to contain_exactly(new_sector)
        expect(grant.categories).to contain_exactly(category)
      end

      it "saves a new comment with its topic, authored by the current user" do
        grant = create(:grant)
        expect {
          patch grant_url(grant),
                params: { grant: { comments_attributes: { "0" => { topic: "Follow-up", body: "Confirmed funds received" } } } }
        }.to change { grant.comments.count }.by(1)

        comment = grant.comments.order(:created_at).last
        expect(comment.body).to eq("Confirmed funds received")
        expect(comment.topic).to eq("Follow-up")
        expect(comment.created_by).to eq(admin)
      end

      it "logs a communication addressed to the grant's funder" do
        grant = create(:grant, funder: organization)
        expect {
          patch grant_url(grant),
                params: { grant: { notifications_attributes: { "0" => { email_subject: "Emailed the funder" } } } }
        }.to change { grant.notifications.count }.by(1)

        note = grant.notifications.last
        expect(note.noticeable).to eq(grant)
        expect(note.email_subject).to eq("Emailed the funder")
        expect(note.recipient_email).to eq(organization.email.presence || "n/a")
      end
    end

    describe "DELETE /destroy" do
      it "destroys the requested grant" do
        grant = create(:grant)
        expect {
          delete grant_url(grant)
        }.to change(Grant, :count).by(-1)
        expect(response).to redirect_to(grants_url)
      end

      it "refuses to destroy a grant that has associated scholarships" do
        grant = create(:grant)
        create(:scholarship, grant:, amount_cents: 1_000)

        expect {
          delete grant_url(grant)
        }.not_to change(Grant, :count)
        expect(response).to redirect_to(grant_url(grant))
        expect(flash[:alert]).to include("scholarships")
      end
    end
  end
end
