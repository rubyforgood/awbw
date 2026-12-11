# frozen_string_literal: true

require "rails_helper"

# Tests the Dedupable concern through CategoriesController (richer config)
# and verifies it also works through SectorsController.
RSpec.describe "Dedupable concern", type: :request do
  def queries_for(path)
    count = 0
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      count += 1 unless payload[:name].to_s.match?(/SCHEMA|TRANSACTION/)
    end
    get path
    ActiveSupport::Notifications.unsubscribe(subscriber)
    expect(response).to have_http_status(:ok)
    count
  end

  let(:admin) { create(:user, :admin) }
  let(:regular_user) { create(:user) }
  let!(:category_type) { create(:category_type) }

  # ============================================================
  # CATEGORIES — full coverage of all 4 dedupe actions
  # ============================================================

  describe "Categories" do
    describe "GET dedupe_index" do
      context "as an admin" do
        before { sign_in admin }

        it "renders successfully" do
          get dedupe_index_categories_path
          expect(response).to have_http_status(:ok)
        end
      end

      context "as a regular user" do
        before { sign_in regular_user }

        it "denies access" do
          get dedupe_index_categories_path
          expect(response).to redirect_to(root_path)
        end
      end

      context "as a guest" do
        it "denies access" do
          get dedupe_index_categories_path
          expect(response).to redirect_to(new_user_session_path)
        end
      end
    end

    describe "GET dedupe_preview" do
      let!(:keep) { create(:category, name: "Keep Me", category_type: category_type, published: true) }
      let!(:delete_rec) { create(:category, name: "Delete Me", category_type: category_type, published: false) }

      context "as an admin" do
        before { sign_in admin }

        it "renders the preview page" do
          get dedupe_preview_categories_path(
            category_to_keep_id: keep.id,
            category_to_delete_id: delete_rec.id
          )
          expect(response).to have_http_status(:ok)
          expect(response.body).to include("Keep Me")
          expect(response.body).to include("Delete Me")
        end

        it "lists audit stamps read-only under Links & history instead of as editable fields" do
          get dedupe_preview_categories_path(
            category_to_keep_id: keep.id,
            category_to_delete_id: delete_rec.id
          )

          expect(response.body).to include("Links &amp; history", "Created by", "Updated at")
          expect(response.body).not_to include("category_to_keep[created_by_id]")
        end

        it "redirects when keep_id is missing" do
          get dedupe_preview_categories_path(
            category_to_delete_id: delete_rec.id
          )
          expect(response).to redirect_to(dedupe_index_categories_path)
        end

        it "redirects when delete_id is missing" do
          get dedupe_preview_categories_path(
            category_to_keep_id: keep.id
          )
          expect(response).to redirect_to(dedupe_index_categories_path)
        end

        it "redirects when both IDs are the same" do
          get dedupe_preview_categories_path(
            category_to_keep_id: keep.id,
            category_to_delete_id: keep.id
          )
          expect(response).to redirect_to(dedupe_index_categories_path)
          follow_redirect!
          expect(response.body).to include("two different")
        end

        it "redirects when a record is not found" do
          get dedupe_preview_categories_path(
            category_to_keep_id: keep.id,
            category_to_delete_id: 999_999
          )
          expect(response).to redirect_to(dedupe_index_categories_path)
          follow_redirect!
          expect(response.body).to include("not found")
        end
      end

      context "as a regular user" do
        before { sign_in regular_user }

        it "denies access" do
          get dedupe_preview_categories_path(
            category_to_keep_id: keep.id,
            category_to_delete_id: delete_rec.id
          )
          expect(response).to redirect_to(root_path)
        end
      end
    end

    describe "PATCH dedupe_update_keep" do
      let!(:keep) { create(:category, name: "Original", category_type: category_type, published: false) }

      context "as an admin" do
        before { sign_in admin }

        it "updates the record and returns 200" do
          patch dedupe_update_keep_categories_path,
                params: { id: keep.id, category_to_keep: { name: "Updated Name" } }

          expect(response).to have_http_status(:ok)
          expect(keep.reload.name).to eq("Updated Name")
        end

        it "updates published status" do
          patch dedupe_update_keep_categories_path,
                params: { id: keep.id, category_to_keep: { published: "1" } }

          expect(response).to have_http_status(:ok)
          expect(keep.reload.published).to be true
        end

        it "returns 422 on failure" do
          patch dedupe_update_keep_categories_path,
                params: { id: keep.id, category_to_keep: { name: "" } }

          expect(response).to have_http_status(:unprocessable_content)
          expect(response.parsed_body).to have_key("error")
        end
      end

      context "as a regular user" do
        before { sign_in regular_user }

        it "denies access" do
          patch dedupe_update_keep_categories_path,
                params: { id: keep.id, category_to_keep: { name: "Nope" } }
          expect(response).to redirect_to(root_path)
          expect(keep.reload.name).to eq("Original")
        end
      end
    end

    describe "POST dedupe_perform" do
      let!(:keep) { create(:category, name: "Keeper", category_type: category_type, published: true) }
      let!(:delete_rec) { create(:category, name: "Duplicate", category_type: category_type, published: false) }
      let!(:workshop) { create(:workshop) }
      let!(:tagging) { create(:categorizable_item, category: delete_rec, categorizable: workshop) }

      context "as an admin" do
        before { sign_in admin }

        it "merges and redirects with success notice" do
          post dedupe_perform_categories_path, params: {
            category_to_delete_id: delete_rec.id,
            category_to_keep_id: keep.id
          }

          expect(response).to redirect_to(dedupe_index_categories_path)
          follow_redirect!
          expect(response.body).to include("merged successfully")
        end

        it "deletes the duplicate record" do
          expect {
            post dedupe_perform_categories_path, params: {
              category_to_delete_id: delete_rec.id,
              category_to_keep_id: keep.id
            }
          }.to change(Category, :count).by(-1)

          expect(Category.exists?(keep.id)).to be true
          expect(Category.exists?(delete_rec.id)).to be false
        end

        it "moves taggings to the keeper" do
          post dedupe_perform_categories_path, params: {
            category_to_delete_id: delete_rec.id,
            category_to_keep_id: keep.id
          }

          expect(CategorizableItem.where(category_id: keep.id).count).to eq(1)
          expect(CategorizableItem.where(category_id: delete_rec.id).count).to eq(0)
        end

        context "with the duplicate's audit stamps" do
          let(:creator) { create(:user) }
          let(:editor) { create(:user) }
          let(:created_at) { Time.zone.parse("2021-12-20 16:00") }
          let(:updated_at) { Time.zone.parse("2023-05-16 17:00") }

          before do
            delete_rec.update_columns(created_at: created_at, created_by_id: creator.id,
                                      updated_at: updated_at, updated_by_id: editor.id)
          end

          def merged_stamps
            Ahoy::Event.where(resource_type: "Category", resource_id: keep.id)
                       .where("name LIKE ?", "%_before_merge.category").order(:time)
          end

          it "keeps who created and last edited it, and when, in the keeper's change log" do
            post dedupe_perform_categories_path, params: { category_to_delete_id: delete_rec.id, category_to_keep_id: keep.id }

            expect(merged_stamps.map { |event| [ event.name, event.time, event.user_id ] }).to eq([
              [ "created_before_merge.category", created_at, creator.id ],
              [ "edited_before_merge.category", updated_at, editor.id ]
            ])
            expect(merged_stamps.first.properties).to include(
              "note" => "Saved during a merge", "merged_from" => "Duplicate (##{delete_rec.id})"
            )
          end

          it "skips the stamps the duplicate's own events already cover" do
            create(:ahoy_event, name: "create.category", time: created_at,
                   properties: { resource_type: "Category", resource_id: delete_rec.id })
            create(:ahoy_event, name: "update.category", time: updated_at,
                   properties: { resource_type: "Category", resource_id: delete_rec.id })

            post dedupe_perform_categories_path, params: { category_to_delete_id: delete_rec.id, category_to_keep_id: keep.id }

            expect(merged_stamps).to be_empty
          end

          it "flags the stamps as kept in the change log on the preview" do
            get dedupe_preview_categories_path(category_to_keep_id: keep.id, category_to_delete_id: delete_rec.id)

            expect(response.body).to include("Kept in change log")
          end
        end

        it "updates the keeper before merging when keep params provided" do
          post dedupe_perform_categories_path, params: {
            category_to_delete_id: delete_rec.id,
            category_to_keep_id: keep.id,
            category_to_keep: { name: "Better Name" }
          }

          expect(keep.reload.name).to eq("Better Name")
        end

        it "redirects to dedupe_index on error" do
          post dedupe_perform_categories_path, params: {
            category_to_delete_id: 999_999,
            category_to_keep_id: keep.id
          }

          expect(response).to redirect_to(dedupe_index_categories_path)
          follow_redirect!
          expect(response.body).to include("Error merging")
        end
      end

      context "as a regular user" do
        before { sign_in regular_user }

        it "denies access and does not merge" do
          expect {
            post dedupe_perform_categories_path, params: {
              category_to_delete_id: delete_rec.id,
              category_to_keep_id: keep.id
            }
          }.not_to change(Category, :count)

          expect(response).to redirect_to(root_path)
        end
      end
    end

    describe "POST dedupe_dismiss" do
      let!(:first) { create(:category, name: "Same Name", category_type: category_type) }
      let!(:second) { create(:category, category_type: category_type).tap { |category| category.update_column(:name, "same name") } }

      context "as an admin" do
        before { sign_in admin }

        it "marks the group as not duplicates and stops suggesting it" do
          get dedupe_index_categories_path
          expect(response.body).to include("Same Name", "Not duplicates")

          expect {
            post dedupe_dismiss_categories_path, params: { record_ids: [ first.id, second.id ] },
              headers: { "HTTP_REFERER" => dedupe_index_categories_url }
          }.to change(NotDuplicatePair, :count).by(1)

          expect(response).to redirect_to(dedupe_index_categories_url)
          follow_redirect!
          expect(response.body).to include("as not duplicates")
          expect(response.body).not_to include("Possible duplicate groups")
        end

        it "drops the card in place and lists the new mark for a Turbo request" do
          create(:category, name: "Other Name", category_type: category_type)
          create(:category, category_type: category_type).update_column(:name, "other name")

          post dedupe_dismiss_categories_path, params: { record_ids: [ first.id, second.id ] }, as: :turbo_stream

          expect(response).to have_http_status(:ok)
          expect(response.body).to include(%(action="replace" target="dedupe-group-#{first.id}-#{second.id}"))
          expect(response.body).to include(%(target="dedupe-group-count"><template>1</template>))
          expect(response.body).to include("Marked as not duplicates (1)", "Marked 2 categories as not duplicates")
        end

        context "with a third record in the group" do
          let!(:third) { create(:category, category_type: category_type).tap { |category| category.update_column(:name, "SAME NAME") } }
          let(:ids) { [ first.id, second.id, third.id ] }

          it "offers each row its own link, only in groups of three or more" do
            create(:category, name: "Other Name", category_type: category_type)
            create(:category, category_type: category_type).update_column(:name, "other name")

            get dedupe_index_categories_path

            expect(response.body.scan(">Not a duplicate<").size).to eq(3)
          end

          it "marks one record apart from the rest and keeps suggesting the rest" do
            post dedupe_dismiss_categories_path, params: { record_ids: ids, odd_one_out_id: second.id }, as: :turbo_stream

            expect(NotDuplicatePair.pluck(:first_record_id, :second_record_id))
              .to contain_exactly([ first.id, second.id ], [ second.id, third.id ])
            expect(response.body).to include(%(target="dedupe-group-#{ids.join("-")}"), %(id="dedupe-group-#{first.id}-#{third.id}"))
            expect(response.body).not_to include(%(id="dedupe-record-#{second.id}"))
          end

          it "refuses a record outside the group" do
            outsider = create(:category, name: "Outsider", category_type: category_type)

            post dedupe_dismiss_categories_path, params: { record_ids: ids, odd_one_out_id: outsider.id }

            expect(response).to have_http_status(:not_found)
            expect(NotDuplicatePair.count).to eq(0)
          end
        end

        it "credits the admin who marked them" do
          post dedupe_dismiss_categories_path, params: { record_ids: [ first.id, second.id ] }

          expect(NotDuplicatePair.last.created_by).to eq(admin)
        end

        it "refuses fewer than two records" do
          expect {
            post dedupe_dismiss_categories_path, params: { record_ids: [ first.id ] }
          }.not_to change(NotDuplicatePair, :count)

          expect(response).to redirect_to(dedupe_index_categories_path)
        end

        it "carries the marks over to the keeper on merge" do
          third = create(:category, name: "Third", category_type: category_type)
          NotDuplicatePair.mark!([ second, third ])

          post dedupe_perform_categories_path, params: { category_to_delete_id: second.id, category_to_keep_id: first.id }

          expect(NotDuplicatePair.pluck(:first_record_id, :second_record_id)).to eq([ [ first.id, third.id ] ])
        end
      end

      context "as a regular user" do
        before { sign_in regular_user }

        it "denies access" do
          expect {
            post dedupe_dismiss_categories_path, params: { record_ids: [ first.id, second.id ] }
          }.not_to change(NotDuplicatePair, :count)

          expect(response).to redirect_to(root_path)
        end
      end
    end

    describe "marked as not duplicates" do
      let!(:first) { create(:category, name: "Same Name", category_type: category_type) }
      let!(:second) { create(:category, category_type: category_type).tap { |category| category.update_column(:name, "same name") } }
      let!(:pair) { NotDuplicatePair.mark!([ first, second ]) && NotDuplicatePair.last }

      context "as an admin" do
        before { sign_in admin }

        it "counts marked pairs and lists them only when shown" do
          get dedupe_index_categories_path
          expect(response.body).to include("Marked as not duplicates (1)")
          expect(response.body).not_to include("Undo")

          get dedupe_index_categories_path(show_marked: "1")
          expect(response.body).to include("Undo", "ID #{first.id}", "ID #{second.id}")
        end

        it "undoes a mark so the pair is suggested again" do
          index_url = "http://www.example.com#{dedupe_index_categories_path(show_marked: "1")}"

          expect {
            delete dedupe_restore_categories_path, params: { pair_id: pair.id }, headers: { "HTTP_REFERER" => index_url }
          }.to change(NotDuplicatePair, :count).by(-1)

          expect(response).to redirect_to("#{index_url}#not-duplicates")
          follow_redirect!
          expect(response.body).to include("Possible duplicate groups")
          expect(response.body).not_to include("Marked as not duplicates")
        end

        it "won't undo another model's mark" do
          sector_pair = NotDuplicatePair.create!(record_type: "Sector", first_record_id: 1, second_record_id: 2)

          delete dedupe_restore_categories_path, params: { pair_id: sector_pair.id }

          expect(response).to have_http_status(:not_found)
          expect(NotDuplicatePair.exists?(sector_pair.id)).to be(true)
        end
      end

      context "as a regular user" do
        before { sign_in regular_user }

        it "denies undo" do
          expect {
            delete dedupe_restore_categories_path, params: { pair_id: pair.id }
          }.not_to change(NotDuplicatePair, :count)

          expect(response).to redirect_to(root_path)
        end
      end
    end
  end

  # ============================================================
  # SECTORS — verify the concern works for a second model
  # ============================================================

  describe "Sectors" do
    describe "GET dedupe_index" do
      before { sign_in admin }

      it "renders successfully" do
        get dedupe_index_sectors_path
        expect(response).to have_http_status(:ok)
      end
    end

    describe "GET dedupe_preview" do
      before { sign_in admin }

      let!(:keep) { create(:sector, name: "Keep Sector", published: true) }
      let!(:delete_rec) { create(:sector, name: "Delete Sector", published: false) }

      it "renders the preview page" do
        get dedupe_preview_sectors_path(
          sector_to_keep_id: keep.id,
          sector_to_delete_id: delete_rec.id
        )
        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Keep Sector")
      end

      it "redirects when a record is not found" do
        get dedupe_preview_sectors_path(
          sector_to_keep_id: keep.id,
          sector_to_delete_id: 999_999
        )
        expect(response).to redirect_to(dedupe_index_sectors_path)
      end
    end

    describe "PATCH dedupe_update_keep" do
      before { sign_in admin }

      let!(:keep) { create(:sector, name: "Original Sector", published: false) }

      it "updates the record" do
        patch dedupe_update_keep_sectors_path,
              params: { id: keep.id, sector_to_keep: { name: "Updated Sector" } }

        expect(response).to have_http_status(:ok)
        expect(keep.reload.name).to eq("Updated Sector")
      end
    end

    describe "POST dedupe_perform" do
      before { sign_in admin }

      let!(:keep) { create(:sector, name: "Keep Sector", published: true) }
      let!(:delete_rec) { create(:sector, name: "Dup Sector", published: false) }
      let!(:workshop) { create(:workshop) }
      let!(:tagging) { create(:sectorable_item, sector: delete_rec, sectorable: workshop) }

      it "merges and redirects with success notice" do
        expect {
          post dedupe_perform_sectors_path, params: {
            sector_to_delete_id: delete_rec.id,
            sector_to_keep_id: keep.id
          }
        }.to change(Sector, :count).by(-1)

        expect(response).to redirect_to(dedupe_index_sectors_path)
        expect(SectorableItem.where(sector_id: keep.id).count).to eq(1)
      end
    end
  end

  # ============================================================
  # ORGANIZATIONS — FK-based model with a custom candidate finder
  # ============================================================

  describe "Organizations" do
    before { sign_in admin }

    describe "GET dedupe_index" do
      it "renders and surfaces candidate groups from the duplicate finder" do
        create(:organization, name: "Hope Center")
        create(:organization, name: "Hope-Center")

        get dedupe_index_organizations_path

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Same name")
      end

      it "does not issue more queries as more candidates are listed" do
        create_candidate_pairs = ->(count) do
          count.times do
            name = "Shelter #{SecureRandom.hex(4)}"
            [ name, "#{name} Inc" ].each { |org_name| create(:address, addressable: create(:organization, name: org_name)) }
          end
        end
        create_candidate_pairs.call(1)
        queries_for(dedupe_index_organizations_path)
        baseline = queries_for(dedupe_index_organizations_path)

        create_candidate_pairs.call(3)

        expect(queries_for(dedupe_index_organizations_path)).to eq(baseline)
      end
    end

    describe "GET dedupe_preview" do
      let!(:keep) { create(:organization, name: "Keep Org") }
      let!(:delete_rec) { create(:organization, name: "Delete Org") }
      before { create(:affiliation, organization: delete_rec) }

      it "renders the preview with a reassignment summary and curated fields" do
        get dedupe_preview_organizations_path(
          organization_to_keep_id: keep.id,
          organization_to_delete_id: delete_rec.id
        )

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Keep Org", "Delete Org")
        expect(response.body).to include("Connected records that will move", "Affiliations")
        expect(response.body).to include("Website url")
        expect(response.body).not_to include("Profile show age ranges")
      end

      it "shows each organization's audit stamps side by side and flags the deleted one's as kept in the change log" do
        creator = create(:user)
        keep.update_columns(created_at: Time.zone.local(2019, 3, 4, 12))
        delete_rec.update_columns(created_at: Time.zone.local(2024, 7, 8, 12), created_by_id: creator.id)

        get dedupe_preview_organizations_path(
          organization_to_keep_id: keep.id,
          organization_to_delete_id: delete_rec.id
        )

        page = Nokogiri::HTML(response.body)
        row_for = ->(label, index) { page.css("span").select { |span| span.text == label }[index].parent }
        expect(row_for.call("Created at", 0).text).to include("2024-07-08", "Kept in change log")
        expect(row_for.call("Created at", 1).text).to include("2019-03-04")
        expect(row_for.call("Created at", 1).text).not_to include("Kept in change log")
        expect(row_for.call("Created by", 0).text).to include(creator.name, "Kept in change log")
        expect(row_for.call("Created by", 1).text).to include("(none)")
        expect(row_for.call("Created by", 1).text).not_to include("Kept in change log")
        expect(page.text).to include("Updated at", "Updated by")
        expect(response.body.index("Created at")).to be > response.body.index("Links &amp; history")
      end

      it "marks a deleted organization's link as filling the keeper's empty one, else dropped" do
        parent = create(:organization, name: "Roof Org")
        delete_rec.update_columns(parent_id: parent.id)
        parent_rows = -> { Nokogiri::HTML(response.body).css("span").select { |span| span.text == "Parent" }.map(&:parent) }

        get dedupe_preview_organizations_path(organization_to_keep_id: keep.id, organization_to_delete_id: delete_rec.id)
        delete_row, keep_row = parent_rows.call
        expect(delete_row.text).to include("Roof Org", "Fills the keeper")
        expect(keep_row.text).not_to include("Stays linked")

        keep.update_columns(parent_id: create(:organization, name: "Other Roof").id)
        get dedupe_preview_organizations_path(organization_to_keep_id: keep.id, organization_to_delete_id: delete_rec.id)
        delete_row, keep_row = parent_rows.call
        expect(delete_row.text).to include("Roof Org", "Will be dropped")
        expect(keep_row.text).to include("Other Roof", "Stays linked")
      end

      it "leaves a blank status blank instead of preselecting one" do
        keep.update_column(:organization_status_id, nil)

        get dedupe_preview_organizations_path(
          organization_to_keep_id: keep.id,
          organization_to_delete_id: delete_rec.id
        )

        status_select = Nokogiri::HTML(response.body).at_css("select[name$='[organization_status_id]']")
        expect(status_select.at_css("option[selected]")).to be_nil
        expect(status_select.at_css("option[value='']").text).to eq("(none)")
      end
    end

    describe "PATCH dedupe_update_keep" do
      it "autosaves a keeper that has no status" do
        keep = create(:organization, name: "Keep Org")
        keep.update_column(:organization_status_id, nil)

        patch dedupe_update_keep_organizations_path,
              params: { id: keep.id, organization_to_keep: { name: "Renamed Org" } }

        expect(response).to have_http_status(:ok)
        expect(keep.reload.name).to eq("Renamed Org")
      end
    end

    describe "POST dedupe_perform" do
      let!(:keep) { create(:organization, name: "Keeper Org") }
      let!(:delete_rec) { create(:organization, name: "Duplicate Org") }
      let!(:report) { create(:workshop_monthly_report, organization: delete_rec) }

      it "merges, reassigns FK associations, and deletes the duplicate" do
        expect {
          post dedupe_perform_organizations_path, params: {
            organization_to_delete_id: delete_rec.id,
            organization_to_keep_id: keep.id
          }
        }.to change(Organization, :count).by(-1)

        expect(response).to redirect_to(dedupe_index_organizations_path)
        expect(Organization.exists?(delete_rec.id)).to be false
        expect(report.reload.organization_id).to eq(keep.id)
      end

      it "fills the keeper's empty links from the duplicate and keeps the ones it has" do
        keep_wt, delete_wt = create_list(:windows_type, 2)
        parent = create(:organization)
        keep.update_columns(windows_type_id: keep_wt.id)
        delete_rec.update_columns(windows_type_id: delete_wt.id, parent_id: parent.id)

        post dedupe_perform_organizations_path, params: {
          organization_to_delete_id: delete_rec.id,
          organization_to_keep_id: keep.id
        }

        expect(keep.reload.parent).to eq(parent)
        expect(keep.windows_type).to eq(keep_wt)
      end

      it "applies keep-field edits before merging" do
        post dedupe_perform_organizations_path, params: {
          organization_to_delete_id: delete_rec.id,
          organization_to_keep_id: keep.id,
          organization_to_keep: { name: "Canonical Org" }
        }

        expect(keep.reload.name).to eq("Canonical Org")
      end

      it "blocks the merge when an association would be orphaned" do
        create(:other_response, promotable: delete_rec)

        get dedupe_preview_organizations_path(
          organization_to_delete_id: delete_rec.id,
          organization_to_keep_id: keep.id
        )
        expect(response.body).to include("Merge blocked")

        expect {
          post dedupe_perform_organizations_path, params: {
            organization_to_delete_id: delete_rec.id,
            organization_to_keep_id: keep.id
          }
        }.not_to change(Organization, :count)
        expect(response).to redirect_to(dedupe_index_organizations_path)
        expect(Organization.exists?(delete_rec.id)).to be true
      end

      it "moves the duplicate's phones onto the keeper, folding a shared number into one" do
        keep.contact_methods.create!(kind: "phone", value: "555-0100", primary: true, filemaker_code: "10")
        delete_rec.contact_methods.create!(kind: "phone", value: "555-0100", primary: true, filemaker_code: "11")
        delete_rec.contact_methods.create!(kind: "phone", value: "555-0199")

        post dedupe_perform_organizations_path, params: {
          organization_to_delete_id: delete_rec.id,
          organization_to_keep_id: keep.id
        }

        expect(keep.contact_methods.order(:id).pluck(:value, :primary, :filemaker_code))
          .to eq([ [ "555-0100", true, "10, 11" ], [ "555-0199", false, nil ] ])
      end

      it "combines both organizations' FileMaker codes onto the keeper" do
        keep.update!(filemaker_code: "FM-100")
        delete_rec.update!(filemaker_code: "FM-273")

        post dedupe_perform_organizations_path, params: {
          organization_to_delete_id: delete_rec.id,
          organization_to_keep_id: keep.id
        }

        expect(keep.reload.filemaker_code).to eq("FM-100, FM-273")
      end

      it "merges when neither organization has a status" do
        keep.update_column(:organization_status_id, nil)
        delete_rec.update_column(:organization_status_id, nil)

        expect {
          post dedupe_perform_organizations_path, params: {
            organization_to_delete_id: delete_rec.id,
            organization_to_keep_id: keep.id,
            organization_to_keep: { name: "Canonical Org", organization_status_id: "" }
          }
        }.to change(Organization, :count).by(-1)

        expect(response).to redirect_to(dedupe_index_organizations_path)
        expect(keep.reload).to have_attributes(name: "Canonical Org", organization_status_id: nil)
      end

      it "reassigns the duplicate's invoices instead of blocking the merge" do
        invoice = create(:invoice, invoicee: delete_rec)

        post dedupe_perform_organizations_path, params: {
          organization_to_delete_id: delete_rec.id,
          organization_to_keep_id: keep.id
        }

        expect(response).to redirect_to(dedupe_index_organizations_path)
        follow_redirect!
        expect(response.body).to include("merged successfully")
        expect(invoice.reload.invoicee).to eq(keep)
      end

      describe "addresses" do
        def org_address(organization, primary: false, **overrides)
          attrs = {
            street_address: "1 Main St", city: "Springfield", state: "CA", zip_code: "90001",
            country: "USA", county: "LA", district: nil, address_type: "work", locality: "LA City"
          }.merge(overrides)
          create(:address, addressable: organization, primary: primary, **attrs)
        end

        def merge!
          post dedupe_perform_organizations_path, params: {
            organization_to_delete_id: delete_rec.id,
            organization_to_keep_id: keep.id
          }
        end

        it "merges identical addresses into one on the keeper" do
          org_address(keep)
          org_address(delete_rec)

          merge!

          follow_redirect!
          expect(response.body).to include("merged successfully")
          expect(keep.reload.addresses.count).to eq(1)
        end

        it "keeps addresses that differ in any detail" do
          org_address(keep)
          org_address(delete_rec, street_address: "2 Other St")

          merge!

          expect(keep.reload.addresses.count).to eq(2)
        end

        it "keeps the keeper's primary and demotes the incoming address" do
          keep_address = org_address(keep, primary: true)
          org_address(delete_rec, street_address: "2 Other St", primary: true)

          merge!

          primaries = keep.reload.addresses.where(primary: true)
          expect(primaries.pluck(:id)).to eq([ keep_address.id ])
        end

        it "repoints an affiliation's organization address onto the surviving address" do
          keep_address = org_address(keep)
          dupe_address = org_address(delete_rec)
          affiliation = create(:affiliation, organization: delete_rec, organization_address: dupe_address)

          merge!

          expect(affiliation.reload.organization_id).to eq(keep.id)
          expect(affiliation.organization_address_id).to eq(keep_address.id)
        end
      end
    end
  end

  # ============================================================
  # PEOPLE — FK-based model with a candidate finder and a merge guard
  # ============================================================

  describe "People" do
    before { sign_in admin }

    describe "GET dedupe_index" do
      it "renders and surfaces candidate groups from the duplicate finder" do
        create(:person, first_name: "Jane", last_name: "Doe", email: "jane@example.com", user: nil)
        create(:person, first_name: "Jane", last_name: "Doe", email: "jane@work.com", user: nil)

        get dedupe_index_people_path

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Same name")
      end

      it "links each candidate's name and email to their edit page" do
        jane = create(:person, first_name: "Jane", last_name: "Doe", email: "jane@example.com", user: nil)
        create(:person, first_name: "Jane", last_name: "Doe", email: "jane@work.com", user: nil)

        get dedupe_index_people_path

        edit_link = %(href="#{edit_person_path(jane, return_to: "dedupe")}")
        expect(response.body.scan(edit_link).size).to eq(2)
      end

      it "does not issue more queries as more candidates are listed" do
        create_candidate_pairs = ->(count) do
          count.times do
            last_name = "Dup#{SecureRandom.hex(4)}"
            2.times { create(:person, first_name: "Pat", last_name: last_name, email: "#{SecureRandom.hex(4)}@example.com") }
          end
        end
        create_candidate_pairs.call(1)
        queries_for(dedupe_index_people_path)
        baseline = queries_for(dedupe_index_people_path)

        create_candidate_pairs.call(3)

        expect(queries_for(dedupe_index_people_path)).to eq(baseline)
      end

      it "returns from the person edit page to their row on the deduper" do
        person = create(:person, user: nil)
        row = dedupe_index_people_path(anchor: "dedupe-record-#{person.id}")

        get edit_person_path(person, return_to: "dedupe")
        expect(response.body).to include(%(href="#{row}"), "Dedupe people")

        patch person_path(person), params: { person: { first_name: "Updated" }, return_to: "dedupe" }
        expect(response).to redirect_to(row)
      end

      it "keeps an admin's original credit on a mark a merge carries over" do
        jane, twin, other = %w[jane twin other].map { |name| create(:person, email: "#{name}@example.com", user: nil) }
        marker = create(:user, :admin)
        pair = NotDuplicatePair.create!(record_type: "Person", first_record_id: twin.id, second_record_id: other.id, created_by: marker)

        post dedupe_perform_people_path, params: { person_to_delete_id: twin.id, person_to_keep_id: jane.id }

        expect(pair.reload).to have_attributes(first_record_id: jane.id, second_record_id: other.id, created_by: marker)
      end

      it "leaves out people marked as not duplicates" do
        jane = create(:person, first_name: "Jane", last_name: "Doe", email: "jane@example.com", user: nil)
        twin = create(:person, first_name: "Jane", last_name: "Doe", email: "twin@example.com", user: nil)
        NotDuplicatePair.mark!([ jane, twin ])

        get dedupe_index_people_path

        expect(response.body).to include("No likely duplicate people detected")
      end
    end

    describe "filtering by match type" do
      let!(:coded) { %w[a b].map { |name| create(:person, first_name: "Cody", last_name: name * 3, email: "cody-#{name}@example.com", filemaker_code: "FM777", user: nil) } }
      let!(:named) { %w[c d].map { |name| create(:person, first_name: "Jane", last_name: "Doe", email: "jane-#{name}@example.com", user: nil) } }
      let(:page) { Nokogiri::HTML(response.body) }
      let(:listed_ids) { page.css("li[id^='dedupe-record-']").map { |row| row["id"].delete_prefix("dedupe-record-").to_i } }
      let(:filter_labels) { page.css("#dedupe-match-filter a").map { |link| link.text.squish } }

      it "offers each match type found, with its count" do
        get dedupe_index_people_path

        expect(listed_ids).to match_array((coded + named).map(&:id))
        expect(filter_labels).to eq([ "All (2)", "Same name (1)", "Same FileMaker code (1)" ])
      end

      it "shows only the groups that matched that way" do
        get dedupe_index_people_path(match: "filemaker_code")

        expect(listed_ids).to match_array(coded.map(&:id))
        expect(page.at_css("#dedupe-group-count").text).to eq("1")
        expect(page.at_css("#dedupe-match-filter a[aria-current]").text.squish).to eq("Same FileMaker code (1)")
      end

      it "ignores an unknown match type" do
        get dedupe_index_people_path(match: "bogus")

        expect(listed_ids).to match_array((coded + named).map(&:id))
      end

      it "keeps the filters when nothing matches the chosen one" do
        get dedupe_index_people_path(match: "email")

        expect(listed_ids).to be_empty
        expect(response.body).to include("No possible duplicates match this filter")
        expect(filter_labels).to include("All (2)", "Shared email (0)")
      end

      it "carries the filter through the preview and back after the merge" do
        get dedupe_index_people_path(match: "filemaker_code")
        preview = page.css("a").find { |link| link.text.include?("Preview merge") }["href"]
        expect(preview).to include("match=filemaker_code")

        get preview
        preview_page = Nokogiri::HTML(response.body)
        expect(preview_page.at_css("input[name='match']")["value"]).to eq("filemaker_code")
        expect(preview_page.css("a").find { |link| link.text.include?("Cancel") }["href"]).to eq(dedupe_index_people_path(match: "filemaker_code"))

        post dedupe_perform_people_path, params: { person_to_delete_id: coded.last.id, person_to_keep_id: coded.first.id, match: "filemaker_code" }
        expect(response).to redirect_to(dedupe_index_people_path(match: "filemaker_code"))
      end

      it "carries the filter through a person's edit page" do
        person = coded.first
        row = dedupe_index_people_path(match: "filemaker_code", anchor: "dedupe-record-#{person.id}")

        get dedupe_index_people_path(match: "filemaker_code")
        expect(page.css("a").pluck("href")).to include(edit_person_path(person, return_to: "dedupe", match: "filemaker_code"))

        get edit_person_path(person, return_to: "dedupe", match: "filemaker_code")
        edit_page = Nokogiri::HTML(response.body)
        expect(edit_page.css("a").pluck("href")).to include(row)
        expect(edit_page.at_css("input[name='match']")["value"]).to eq("filemaker_code")

        patch person_path(person), params: { person: { first_name: "Updated" }, return_to: "dedupe", match: "filemaker_code" }
        expect(response).to redirect_to(row)
      end

      it "refreshes the filter counts when a group is marked as not duplicates" do
        post dedupe_dismiss_people_path, params: { record_ids: coded.map(&:id), match: "filemaker_code" }, as: :turbo_stream

        filter = Nokogiri::HTML.fragment(response.body).at_css("turbo-stream[target='dedupe-match-filter'] template")
        expect(filter.css("a").map { |link| link.text.squish }).to eq([ "All (1)", "Same name (1)", "Same FileMaker code (0)" ])
        expect(response.body).to match(/target="dedupe-group-count"><template>0</)
      end
    end

    describe "GET dedupe_preview" do
      let!(:keep) { create(:person, first_name: "Keep", last_name: "Person", user: nil) }
      let!(:delete_rec) { create(:person, first_name: "Delete", last_name: "Person", user: nil) }
      before { create(:affiliation, person: delete_rec) }

      it "renders the preview with a reassignment summary and curated fields" do
        get dedupe_preview_people_path(
          person_to_keep_id: keep.id,
          person_to_delete_id: delete_rec.id
        )

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Keep", "Delete")
        expect(response.body).to include("Connected records that will move", "Affiliations")
        expect(response.body).to include("Date of birth")
        expect(response.body).to include("Show age ranges", "Profile is searchable", "Display name", "Author credit reconciled at")
        expect(response.body.index("Profile settings")).to be < response.body.index("Display name")
        expect(response.body.index("Social media")).to be < response.body.index("Facebook url")
        expect(response.body).to include("Name &amp; Email", "Details", "About")
      end

      it "labels and orders the name fields like the person form" do
        delete_rec.update!(middle_name: "Quinn", legal_first_name: "Robert")

        get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)

        labels = [ "First/preferred name", "Middle name", "Last name", "Other first name", "First/preferred pronunciation" ]
        expect(labels.map { |label| left_row_for(label) }).to all(be_present)
        expect(labels.map { |label| response.body.index(">#{label}<") }).to eq(labels.map { |label| response.body.index(">#{label}<") }.sort)
        expect(left_row_for("Middle name").text).to include("Quinn")
        expect(left_row_for("Other first name").text).to include("Robert")
      end

      it "lists each person's activity, which moves to the keeper" do
        create_list(:ahoy_event, 2, name: "view.person", resource_type: "Person", resource_id: delete_rec.id)

        get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)

        page_text = Nokogiri::HTML(response.body).text.squish
        expect(page_text).to include("Activity (2) Moves to keeper")
        expect(response.body).not_to include("+2 more")
        expect(Nokogiri::HTML(response.body).at_xpath("//summary[.//a[text()='Activity']]")).to be_nil
        activity_link = Nokogiri::HTML(response.body).at_css("a[href='#{admin_activities_events_path(resource_type: "Person", resource_id: delete_rec.id)}']")
        expect(activity_link&.text).to eq("Activity")
      end

      it "shows each person's display name preference by its label" do
        delete_rec.update!(display_name_preference: "first_name_only")
        keep.update!(display_name_preference: "full_name")

        get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)

        expect(left_row_for("Display name").text).to include("First name only", "Will be dropped")
      end

      it "names both people by full name, not their display preference" do
        keep.update!(display_name_preference: "first_name_only")
        delete_rec.update!(display_name_preference: "first_name_last_initial")

        get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)

        headers = Nokogiri::HTML(response.body).css("strong").map { |node| node.text.squish }
        expect(headers).to include("Keep Person", "Delete Person")
        expect(headers).not_to include("Keep", "Delete P.")
      end

      def left_row_for(label)
        Nokogiri::HTML(response.body).at_xpath("//div[contains(@class, 'mb-1') and normalize-space(text())='#{label}']/..")
      end

      it "flags a differing value as dropped" do
        delete_rec.update!(pronouns: "they/them")
        keep.update!(pronouns: "she/her")

        get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)

        expect(left_row_for("Pronouns").text).to include("Will be dropped")
      end

      it "doesn't flag a blank or whitespace value as dropped" do
        delete_rec.update_columns(pronouns: "   ")
        keep.update!(pronouns: "she/her")

        get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)

        expect(left_row_for("Pronouns").text).not_to include("Will be dropped")
      end

      it "flags a member since that fills the keeper's blank one" do
        delete_rec.update!(member_since: Date.new(2026, 1, 1))
        keep.update!(member_since: nil)

        get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)

        expect(left_row_for("Member since").text).to include("Fills the keeper")
        expect(left_row_for("Member since").text).not_to include("Will be dropped")
      end

      it "shows the profile fields the merge fills, including yes flags" do
        delete_rec.update!(bio: "Longtime facilitator", blog_contributor: true)
        keep.update!(bio: nil, blog_contributor: false)

        get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)

        expect(left_row_for("Bio").text).to include("Fills the keeper")
        expect(left_row_for("Blog contributor").text).to include("Fills the keeper")
      end

      it "doesn't flag a no flag as dropped when the keeper's is yes" do
        delete_rec.update!(anonymous_contributions: false)
        keep.update!(anonymous_contributions: true)

        get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)

        expect(left_row_for("Anonymous contributions").text).not_to include("Will be dropped", "Fills the keeper")
      end

      it "shows the duplicate's notes being added to the keeper's" do
        delete_rec.update!(notes: "Prefers phone")
        keep.update!(notes: "Met at conference")

        get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)

        expect(left_row_for("Notes").text).to include("On merge: added to the keeper's notes")
      end

      it "flags a member since as dropped when the keeper has its own" do
        delete_rec.update!(member_since: Date.new(2026, 1, 1))
        keep.update!(member_since: Date.new(2020, 5, 1))

        get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)

        expect(left_row_for("Member since").text).to include("Will be dropped")
      end
    end

    describe "POST dedupe_perform" do
      let!(:keep) { create(:person, first_name: "Keeper", last_name: "Person", user: nil) }
      let!(:delete_rec) { create(:person, first_name: "Duplicate", last_name: "Person", user: nil) }
      let!(:affiliation) { create(:affiliation, person: delete_rec) }

      it "merges, reassigns FK associations, and deletes the duplicate" do
        expect {
          post dedupe_perform_people_path, params: {
            person_to_delete_id: delete_rec.id,
            person_to_keep_id: keep.id
          }
        }.to change(Person, :count).by(-1)

        expect(response).to redirect_to(dedupe_index_people_path)
        expect(Person.exists?(delete_rec.id)).to be false
        expect(affiliation.reload.person_id).to eq(keep.id)
      end

      it "names who was just merged on the returned index and links the kept person's profile" do
        delete_rec.update!(email: "duplicate@example.com")
        keep.update!(email: "keeper@example.com")
        post dedupe_perform_people_path, params: { person_to_delete_id: delete_rec.id, person_to_keep_id: keep.id }
        follow_redirect!

        banner = Nokogiri::HTML(response.body).at_css("[role=status]")
        expect(banner.text.squish).to include("Keeper Person · keeper@example.com · ID #{keep.id} was kept. " \
                                              "Duplicate Person · duplicate@example.com · ID #{delete_rec.id} was merged into the kept person, then deleted.")
        expect(banner.at_css("a[href='#{person_path(keep)}']").text).to eq("Keeper Person · keeper@example.com · ID #{keep.id}")

        get dedupe_index_people_path
        expect(response.body).not_to include("was merged into the kept person")
      end

      it "names the merged people by full name, email, and ID, not their display preference" do
        keep.update!(display_name_preference: "first_name_only", email: "keeper@example.com")
        delete_rec.update!(display_name_preference: "last_name_only", email: "duplicate@example.com")

        post dedupe_perform_people_path, params: { person_to_delete_id: delete_rec.id, person_to_keep_id: keep.id }

        deleted = "Duplicate Person · duplicate@example.com · ID #{delete_rec.id}"
        kept = "Keeper Person · keeper@example.com · ID #{keep.id}"
        expect(flash[:notice]).to include("'#{deleted}' was merged into '#{kept}'")
        follow_redirect!
        banner = Nokogiri::HTML(response.body).at_css("[role=status]")
        expect(banner.text.squish).to include("#{kept} was kept. #{deleted} was merged into the kept person, then deleted.")
      end

      it "leaves the keeper's empty created by alone instead of filling it from the duplicate" do
        keep.update_columns(created_by_id: nil)
        delete_rec.update_columns(created_by_id: create(:user).id)

        post dedupe_perform_people_path, params: { person_to_delete_id: delete_rec.id, person_to_keep_id: keep.id }

        expect(Person.exists?(delete_rec.id)).to be false
        expect(keep.reload.created_by_id).to be_nil
      end

      it "lets the keeper adopt the duplicate's name and email despite the uniqueness index" do
        keep.update!(first_name: "Sam", last_name: "Twin", email: "twin.old@example.com")
        dupe = create(:person, first_name: "Sam", last_name: "Twin", email: "twin@example.com", user: nil)

        expect {
          post dedupe_perform_people_path, params: {
            person_to_delete_id: dupe.id,
            person_to_keep_id: keep.id,
            person_to_keep: { first_name: "Sam", last_name: "Twin", email: "twin@example.com", notes: "Canonical record" }
          }
        }.to change(Person, :count).by(-1)

        expect(Person.exists?(dupe.id)).to be false
        expect(keep.reload.notes).to eq("Canonical record")
      end

      it "combines both people's FileMaker codes onto the keeper" do
        keep.update!(filemaker_code: "00006")
        delete_rec.update!(filemaker_code: "00012")

        post dedupe_perform_people_path, params: {
          person_to_delete_id: delete_rec.id,
          person_to_keep_id: keep.id
        }

        expect(keep.reload.filemaker_code).to eq("00006, 00012")
      end

      it "fills the keeper's blank member since from the duplicate" do
        keep.update!(member_since: nil)
        delete_rec.update!(member_since: Date.new(2026, 1, 1))

        post dedupe_perform_people_path, params: {
          person_to_delete_id: delete_rec.id,
          person_to_keep_id: keep.id,
          person_to_keep: { member_since: "" }
        }

        expect(keep.reload.member_since).to eq(Date.new(2026, 1, 1))
      end

      it "fills the keeper's blank profile fields and yes flags from the duplicate" do
        keep.update!(bio: nil, linked_in_url: nil, anonymous_contributions: false, pronouns: "she/her")
        delete_rec.update!(bio: "Longtime facilitator", linked_in_url: "https://linkedin.example/dupe",
                           anonymous_contributions: true, pronouns: "they/them")

        post dedupe_perform_people_path, params: {
          person_to_delete_id: delete_rec.id,
          person_to_keep_id: keep.id,
          person_to_keep: { bio: "", anonymous_contributions: "0" }
        }

        keep.reload
        expect(keep.bio).to eq("Longtime facilitator")
        expect(keep.linked_in_url).to eq("https://linkedin.example/dupe")
        expect(keep.anonymous_contributions).to be true
        expect(keep.pronouns).to eq("she/her")
      end

      it "adds the duplicate's notes below the keeper's" do
        keep.update!(notes: "Met at conference")
        delete_rec.update!(notes: "Prefers phone")

        post dedupe_perform_people_path, params: { person_to_delete_id: delete_rec.id, person_to_keep_id: keep.id }

        expect(keep.reload.notes).to eq("Met at conference\n\nPrefers phone")
      end

      it "doesn't repeat notes the keeper already holds" do
        keep.update!(notes: "Met at conference. Prefers phone")
        delete_rec.update!(notes: "Prefers phone")

        post dedupe_perform_people_path, params: { person_to_delete_id: delete_rec.id, person_to_keep_id: keep.id }

        expect(keep.reload.notes).to eq("Met at conference. Prefers phone")
      end

      it "keeps the keeper's own member since over the duplicate's" do
        keep.update!(member_since: Date.new(2020, 5, 1))
        delete_rec.update!(member_since: Date.new(2026, 1, 1))

        post dedupe_perform_people_path, params: { person_to_delete_id: delete_rec.id, person_to_keep_id: keep.id }

        expect(keep.reload.member_since).to eq(Date.new(2020, 5, 1))
      end

      describe "a keeper with a login" do
        let!(:login) { create(:user, person: keep, email: "keeper.login@example.com") }

        it "locks the keeper's primary email on the preview" do
          get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)

          html = Nokogiri::HTML(response.body)
          expect(html.at_css("input[name$='person_to_keep][email]']")).to be_nil
          expect(html.at_css("[data-locked-field='email']").text).to include(keep.reload.email, "user account")
          expect(html.at_css("input[name$='person_to_keep][email_2]']")).to be_present
        end

        it "shows each login's pending email change, dropped with a folded login" do
          login.update_columns(unconfirmed_email: "keeper.new@example.com", last_sign_in_at: 1.day.ago)
          create(:user, person: delete_rec, email: "dup.login@example.com", unconfirmed_email: "dup.new@example.com")
          delete_rec.update!(email: "dup.login@example.com")

          get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)

          pending_text = ->(email) { Nokogiri::HTML(response.body).at_xpath("//span[contains(., 'Email change pending: #{email}')]/..").text.squish }
          expect(pending_text.call("dup.new@example.com")).to include("Will be dropped")
          expect(pending_text.call("keeper.new@example.com")).not_to include("Will be dropped")
        end

        it "marks only the first folded login's pending email change as moving" do
          login.update_columns(last_sign_in_at: 1.day.ago)
          first, second = %w[first second].map do |name|
            create(:user, person: delete_rec, email: "#{name}.login@example.com").tap { |user| user.update_columns(unconfirmed_email: "#{name}.new@example.com") }
          end
          delete_rec.update!(email: first.email, email_2: second.email)

          get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)

          pending_text = ->(email) { Nokogiri::HTML(response.body).at_xpath("//span[contains(., 'Email change pending: #{email}')]/..").text.squish }
          expect(pending_text.call("first.new@example.com")).to include("Moves to keeper")
          expect(pending_text.call("second.new@example.com")).to include("Will be dropped")
        end

        it "moves a folded login's pending email change to the kept login" do
          login.update_columns(last_sign_in_at: 1.day.ago)
          dup_login = create(:user, person: delete_rec, email: "dup.login@example.com")
          dup_login.update_columns(unconfirmed_email: "dup.new@example.com", confirmation_token: "dup-token")
          delete_rec.update!(email: "dup.login@example.com")

          get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)
          pending = Nokogiri::HTML(response.body).at_xpath("//span[contains(., 'Email change pending: dup.new@example.com')]/..")
          expect(pending.text.squish).to include("Moves to keeper")

          post dedupe_perform_people_path, params: { person_to_delete_id: delete_rec.id, person_to_keep_id: keep.id }

          expect(login.reload).to have_attributes(unconfirmed_email: "dup.new@example.com", confirmation_token: "dup-token")
        end

        it "ignores an inline edit to the keeper's primary email" do
          patch dedupe_update_keep_people_path, params: { id: keep.id, person_to_keep: { email: "picked@example.com" } }

          expect(keep.reload.email).to eq("keeper.login@example.com")
        end

        it "ignores the keeper's primary email on merge" do
          post dedupe_perform_people_path, params: {
            person_to_delete_id: delete_rec.id,
            person_to_keep_id: keep.id,
            person_to_keep: { email: "picked@example.com" }
          }

          expect(keep.reload.email).to eq("keeper.login@example.com")
        end
      end

      describe "emails" do
        before do
          keep.update!(email: "keeper@example.com", email_2: nil)
          delete_rec.update!(email: "dropped@example.com")
        end

        it "saves the duplicate's primary email in the keeper's empty email 2" do
          delete_rec.update!(email_type: "work")

          post dedupe_perform_people_path, params: {
            person_to_delete_id: delete_rec.id,
            person_to_keep_id: keep.id,
            person_to_keep: { email: "keeper@example.com", email_2: "" }
          }

          expect(keep.reload.email).to eq("keeper@example.com")
          expect(keep.email_2).to eq("dropped@example.com")
          expect(keep.email_2_type).to eq("work")
        end

        it "saves the duplicate's email 2 in the keeper's empty email 2 when the primaries match" do
          delete_rec.update!(email: "keeper@example.com", email_2: "dropped.two@example.com", email_2_type: "personal")

          get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)

          page_text = Nokogiri::HTML(response.body).text.squish
          expect(page_text).to include("On merge: saved to Email 2", "On merge: becomes dropped.two@example.com", "On merge: becomes personal")
          %w[Email\ 2 Email\ 2\ type].each do |label|
            row = Nokogiri::HTML(response.body).at_xpath("//div[contains(@class, 'mb-1') and normalize-space(text())='#{label}']/..")
            expect(row.text).not_to include("Will be dropped")
          end

          post dedupe_perform_people_path, params: { person_to_delete_id: delete_rec.id, person_to_keep_id: keep.id }

          expect(keep.reload).to have_attributes(email_2: "dropped.two@example.com", email_2_type: "personal")
        end

        it "leaves the keeper's own email 2 in place" do
          keep.update!(email_2: "keeper.two@example.com")

          post dedupe_perform_people_path, params: { person_to_delete_id: delete_rec.id, person_to_keep_id: keep.id }

          expect(keep.reload.email_2).to eq("keeper.two@example.com")
        end

        it "shows the duplicate's primary email and its type moving into email 2 on the preview" do
          delete_rec.update!(email_type: "work")

          get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)

          expect(response.body).to include("On merge: saved to Email 2", "On merge: becomes dropped@example.com")
          expect(response.body).to include("On merge: saved to Email 2 type", "On merge: becomes work")
          expect(response.body).not_to include("will be dropped. To keep")
        end

        it "fills the keeper's blank email type from the duplicate's type for the same address" do
          keep.update!(email_type: nil)
          delete_rec.update!(email: "Keeper@example.com", email_type: "personal")

          get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)

          page_text = Nokogiri::HTML(response.body).text.squish
          expect(page_text).to include("On merge: fills the keeper's email type", "On merge: becomes personal")

          post dedupe_perform_people_path, params: { person_to_delete_id: delete_rec.id, person_to_keep_id: keep.id }

          expect(keep.reload.email_type).to eq("personal")
        end

        it "marks the duplicate's email that the keeper already has" do
          delete_rec.update!(email: "KEEPER@example.com")

          get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)

          email_row = Nokogiri::HTML(response.body).at_xpath("//div[contains(@class, 'mb-1') and normalize-space(text())='Email']/..")
          expect(email_row.text.squish).to include("Matches keeper")
          expect(email_row.text).not_to include("Will be dropped")
        end

        it "marks the duplicate's login email that the keeper already has" do
          create(:user, person: delete_rec, email: "keeper@example.com")
          delete_rec.update!(email: "keeper@example.com")

          get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)

          email_row = Nokogiri::HTML(response.body).at_xpath("//div[contains(@class, 'mb-1') and normalize-space(text())='Email']/..")
          expect(email_row.text.squish).to include("Matches keeper")
        end

        it "applies what the preview chips say when the form posts the keeper's fields as shown" do
          keep.update!(email_type: nil, display_name_preference: "full_name", profile_show_bio: false,
                       author_credit_reconciled_at: nil)
          delete_rec.update!(email: "keeper@example.com", email_type: "work", email_2: "dropped.two@example.com",
                             email_2_type: "personal", display_name_preference: "first_name_only",
                             profile_show_bio: true, author_credit_reconciled_at: 1.day.ago)

          post dedupe_perform_people_path, params: {
            person_to_delete_id: delete_rec.id,
            person_to_keep_id: keep.id,
            person_to_keep: { email: "keeper@example.com", email_type: "", email_2: "", email_2_type: "",
                              display_name_preference: "full_name", profile_show_bio: "0" }
          }

          expect(keep.reload).to have_attributes(
            email_type: "work", email_2: "dropped.two@example.com", email_2_type: "personal",
            display_name_preference: "full_name", profile_show_bio: false, author_credit_reconciled_at: nil
          )
        end

        it "doesn't move an email type onto a different address" do
          keep.update!(email_type: nil, email_2: "keeper.two@example.com")
          delete_rec.update!(email_type: "work")

          post dedupe_perform_people_path, params: { person_to_delete_id: delete_rec.id, person_to_keep_id: keep.id }

          expect(keep.reload.email_type).to be_nil
        end

        it "lets the login sync fill email 2 when it replaces the keeper's primary" do
          create(:user, person: delete_rec, email: "login@example.com")
          delete_rec.update!(email: "login@example.com")

          post dedupe_perform_people_path, params: { person_to_delete_id: delete_rec.id, person_to_keep_id: keep.id }

          expect(keep.reload.email).to eq("login@example.com")
          expect(keep.email_2).to eq("keeper@example.com")
        end

        it "keeps an email the admin moves into email 2 in the preview" do
          post dedupe_perform_people_path, params: {
            person_to_delete_id: delete_rec.id,
            person_to_keep_id: keep.id,
            person_to_keep: { email_2: "dropped@example.com" }
          }

          expect(keep.reload.email_2).to eq("dropped@example.com")
        end

        it "names the email that will be dropped on the preview" do
          keep.update!(email_2: "keeper.two@example.com")

          get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)

          expect(response.body).to include("dropped@example.com isn&#39;t on the kept person and will be dropped")
        end

        it "doesn't flag an email the kept person already holds" do
          keep.update!(email_2: "Dropped@example.com")

          get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)

          expect(response.body).not_to include("will be dropped. To keep")
        end

        it "logs each autosaved preview edit in the kept person's change log" do
          pushed = []
          allow(Analytics::LifecycleBuffer).to receive(:push) { |payload| pushed << payload }

          patch dedupe_update_keep_people_path, params: { id: keep.id, person_to_keep: { email_2: "dropped@example.com" } }

          update = pushed.find { |payload| payload[:name] == "update.person" }
          expect(update[:properties][:changes]).to include("email_2")
        end

        it "doesn't flag a placeholder email" do
          delete_rec.update!(email: PlaceholderEmail.first)

          get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)

          expect(response.body).not_to include("will be dropped. To keep")
        end
      end

      # invoicee is polymorphic, so it carries no DB foreign key for the schema scan to
      # find — without Person's `has_many :invoices, as: :invoicee` the safeguard sees an
      # unhandled reference and refuses the merge outright.
      it "reassigns the duplicate's invoices instead of blocking the merge" do
        invoice = create(:invoice, invoicee: delete_rec)

        post dedupe_perform_people_path, params: {
          person_to_delete_id: delete_rec.id,
          person_to_keep_id: keep.id
        }

        expect(response).to redirect_to(dedupe_index_people_path)
        follow_redirect!
        expect(response.body).to include("merged successfully")
        expect(invoice.reload.invoicee).to eq(keep)
      end

      describe "memberships" do
        it "blocks the merge when both people have memberships" do
          create(:membership, person: keep)
          create(:membership, person: delete_rec)

          get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)

          expect(response.body).to include("Merge blocked")
          expect(response.body).to include("Both people have memberships")
          expect(response.body).to include("Merge disabled")

          expect {
            post dedupe_perform_people_path, params: {
              person_to_delete_id: delete_rec.id,
              person_to_keep_id: keep.id
            }
          }.not_to change(Person, :count)

          expect(response).to redirect_to(dedupe_index_people_path)
          follow_redirect!
          expect(response.body).to include("Both people have memberships")
        end

        it "blocks even when one side's memberships are locked history" do
          create(:membership, person: keep)
          create(:membership, :renewal_off, person: delete_rec,
            start_date: Date.current - 2.years, end_date: Date.current - 1.year - 1.day,
            locked_at: Time.current)

          expect {
            post dedupe_perform_people_path, params: {
              person_to_delete_id: delete_rec.id,
              person_to_keep_id: keep.id
            }
          }.not_to change(Person, :count)
        end

        it "moves the duplicate's membership, invoice, and payment to the keeper" do
          membership = create(:membership, person: delete_rec)
          invoice = create(:membership_invoice, membership: membership)
          payment = create(:payment, person: delete_rec,
            amount_cents: invoice.cost_cents, amount_cents_remaining: invoice.cost_cents)
          allocation = create(:allocation, source: payment, allocatable: invoice, amount: invoice.cost_cents)

          expect {
            post dedupe_perform_people_path, params: {
              person_to_delete_id: delete_rec.id,
              person_to_keep_id: keep.id
            }
          }.to change(Person, :count).by(-1)

          expect(membership.reload.person_id).to eq(keep.id)
          expect(keep.memberships.reload).to contain_exactly(membership)
          expect(invoice.reload.membership_id).to eq(membership.id)
          expect(allocation.reload).to have_attributes(allocatable: invoice, amount: invoice.cost_cents)
        end

        it "moves every membership when they all belong to the duplicate" do
          old = create(:membership, person: delete_rec,
            start_date: Date.current - 2.years, end_date: Date.current - 1.year - 1.day)
          current = create(:membership, person: delete_rec)

          post dedupe_perform_people_path, params: {
            person_to_delete_id: delete_rec.id,
            person_to_keep_id: keep.id
          }

          expect(keep.memberships.reload).to contain_exactly(old, current)
        end

        it "merges when only the keeper has memberships" do
          membership = create(:membership, person: keep)

          expect {
            post dedupe_perform_people_path, params: {
              person_to_delete_id: delete_rec.id,
              person_to_keep_id: keep.id
            }
          }.to change(Person, :count).by(-1)

          expect(membership.reload.person_id).to eq(keep.id)
          expect(keep.memberships.reload).to contain_exactly(membership)
        end

        it "repoints a membership invoice's invoicee to the keeper" do
          membership = create(:membership, person: keep)
          invoice = create(:membership_invoice, membership: membership, invoicee: delete_rec)

          post dedupe_perform_people_path, params: {
            person_to_delete_id: delete_rec.id,
            person_to_keep_id: keep.id
          }

          expect(invoice.reload.invoicee).to eq(keep)
        end

        it "repoints a membership invoice's attention person to the keeper" do
          membership = create(:membership, person: keep)
          invoice = create(:membership_invoice, membership: membership, attention_person: delete_rec)

          post dedupe_perform_people_path, params: {
            person_to_delete_id: delete_rec.id,
            person_to_keep_id: keep.id
          }

          expect(invoice.reload.attention_person).to eq(keep)
        end

        it "repoints a membership invoice billed to the duplicate's address" do
          membership = create(:membership, person: keep)
          address_attrs = {
            street_address: "1 Main St", city: "Springfield", state: "CA", zip_code: "90001",
            country: "United States", county: "LA", locality: "LA City", address_type: "personal"
          }
          keep_address = create(:address, addressable: keep, primary: true, **address_attrs)
          delete_address = create(:address, addressable: delete_rec, **address_attrs)
          invoice = create(:membership_invoice, membership: membership, bill_to_address: delete_address)

          post dedupe_perform_people_path, params: {
            person_to_delete_id: delete_rec.id,
            person_to_keep_id: keep.id
          }

          expect(invoice.reload.bill_to_address_id).to eq(keep_address.id)
        end
      end

      describe "External Payer" do
        it "blocks merging another person into the External Payer" do
          payer = create(:person, first_name: "External", last_name: "Payer")
          Setting.create!(external_payer_person: payer)

          get dedupe_preview_people_path(person_to_keep_id: payer.id, person_to_delete_id: delete_rec.id)

          expect(response.body).to include("Merge blocked")
          expect(response.body).to include("The External Payer record can&#39;t be merged")

          expect {
            post dedupe_perform_people_path, params: { person_to_delete_id: delete_rec.id, person_to_keep_id: payer.id }
          }.not_to change(Person, :count)
          expect(response).to redirect_to(dedupe_index_people_path)
        end

        it "blocks merging the External Payer into another person" do
          payer = create(:person, first_name: "External", last_name: "Payer")
          Setting.create!(external_payer_person: payer)

          expect {
            post dedupe_perform_people_path, params: { person_to_delete_id: payer.id, person_to_keep_id: keep.id }
          }.not_to change(Person, :count)
          expect(payer.reload).to be_external_payer
        end

        it "blocks merging a shared record" do
          shared = create(:person, first_name: "AWBW", last_name: "Staff")
          Setting.create!(staff_person: shared)

          get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: shared.id)

          expect(response.body).to include("The AWBW Staff record can&#39;t be merged")
        end
      end
    end

    describe "when both people have a linked login" do
      let!(:keep) { create(:person, first_name: "Login", last_name: "One") }
      let!(:delete_rec) { create(:person, first_name: "Login", last_name: "Two") }

      it "surfaces a non-blocking heads-up on the preview and keeps the merge enabled" do
        get dedupe_preview_people_path(
          person_to_keep_id: keep.id,
          person_to_delete_id: delete_rec.id
        )

        expect(response.body).to include("Both people have a login, so the merge folds #{delete_rec.user.email} into #{keep.user.email}")
        expect(response.body).to include("On merge: folds into #{keep.user.email}")
        expect(response.body).not_to include("Merge blocked")
      end

      it "folds the other login into the kept person's when it was used most recently" do
        keep_user = keep.user
        delete_user = delete_rec.user
        keep_user.update_columns(last_sign_in_at: 1.day.ago)
        delete_user.update_columns(last_sign_in_at: 1.week.ago)
        bookmark = create(:bookmark, user: delete_user)

        expect {
          post dedupe_perform_people_path, params: {
            person_to_delete_id: delete_rec.id,
            person_to_keep_id: keep.id
          }
        }.to change(Person, :count).by(-1).and change(User, :count).by(-1)

        expect(Person.exists?(delete_rec.id)).to be false
        expect(User.exists?(delete_user.id)).to be false
        expect(User.where(person_id: keep.id)).to contain_exactly(keep_user)
        expect(bookmark.reload.user_id).to eq(keep_user.id)
      end

      it "records the folded login on the person merge's event, with no separate login merge event" do
        keep.user.update_columns(last_sign_in_at: 1.day.ago)
        folded_email = delete_rec.user.email
        allow(Analytics::AhoyTracker).to receive(:track_event).and_call_original
        expect(Analytics::AhoyTracker).to receive(:track_event).with(anything, "dedupe.person", hash_including(
          folded_logins: [ hash_including("email" => folded_email, "encrypted_password" => "[FILTERED]") ]
        )).and_call_original
        expect(Analytics::AhoyTracker).not_to receive(:track_event).with(anything, "dedupe.user", anything)

        post dedupe_perform_people_path, params: { person_to_delete_id: delete_rec.id, person_to_keep_id: keep.id }
      end

      it "moves the deleted person's login over when it was used most recently" do
        keep_user = keep.user
        delete_user = delete_rec.user
        keep_user.update_columns(last_sign_in_at: 1.week.ago)
        delete_user.update_columns(last_sign_in_at: 1.day.ago)

        post dedupe_perform_people_path, params: { person_to_delete_id: delete_rec.id, person_to_keep_id: keep.id }

        expect(User.exists?(keep_user.id)).to be false
        expect(User.where(person_id: keep.id)).to contain_exactly(delete_user)
      end

      it "blocks the merge when it would fold away the signed-in admin's login" do
        admin.update!(person: delete_rec)
        # Signing in moves the previous sign-in into last_sign_in_at, so this keeps it older than the keeper's.
        admin.update_columns(current_sign_in_at: 3.weeks.ago)
        delete_rec.user.update_columns(last_sign_in_at: 2.weeks.ago)
        keep.user.update_columns(last_sign_in_at: 1.day.ago)

        get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)

        expect(response.body).to include("You&#39;re signed in as #{admin.email}, which this merge folds into")
      end

      it "defaults to the kept person's login when nothing else decides" do
        keep_login_email = keep.user.email
        keep.update!(email: "chosen@example.com")
        create(:affiliation, person: keep)
        create(:affiliation, person: delete_rec)

        get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)
        expect(response.body).to include("into #{keep_login_email} (the kept person&#39;s login)", "primary email becomes #{keep_login_email}")

        post dedupe_perform_people_path, params: { person_to_delete_id: delete_rec.id, person_to_keep_id: keep.id }

        expect(keep.reload.email).to eq(keep_login_email)
        expect(keep.email_2).to eq("chosen@example.com")
      end

      it "prefers the kept person's login when both were last used at the same time" do
        keep_login_email = keep.user.email
        keep.update!(email: "chosen@example.com")
        signed_in_at = 1.day.ago
        keep.user.update_columns(last_sign_in_at: signed_in_at)
        delete_rec.user.update_columns(last_sign_in_at: signed_in_at)

        post dedupe_perform_people_path, params: { person_to_delete_id: delete_rec.id, person_to_keep_id: keep.id }

        expect(keep.reload.email).to eq(keep_login_email)
      end

      it "makes the most recently used login's email the kept person's primary email" do
        keep.update!(email: "chosen@example.com")
        keep.user.update_columns(last_sign_in_at: 1.week.ago)
        delete_rec.user.update_columns(email: "recent.login@example.com", last_sign_in_at: 1.day.ago)

        get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)
        expect(response.body).to include("into recent.login@example.com (the login used most recently)", "primary email becomes recent.login@example.com")

        post dedupe_perform_people_path, params: { person_to_delete_id: delete_rec.id, person_to_keep_id: keep.id }

        expect(keep.reload.email).to eq("recent.login@example.com")
        expect(keep.email_2).to eq("chosen@example.com")
      end

      it "flags what changes beside each email and the winning login" do
        keep.update!(email: "chosen@example.com")
        delete_rec.user.update_columns(email: "recent.login@example.com", last_sign_in_at: 1.day.ago)
        delete_rec.update_columns(email: "recent.login@example.com")

        get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)

        expect(response.body).to include(
          "On merge: becomes recent.login@example.com (the login used most recently)",
          "On merge: becomes chosen@example.com",
          "On merge: becomes the primary email",
          "On merge: its email becomes the primary email"
        )
      end

      it "flags no login email change when the kept person's email already matches the winning login" do
        keep.update!(email_2: "keeper.two@example.com")

        get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)

        expect(response.body).not_to include("On merge: becomes", "On merge: its email becomes")
      end

      it "falls back to the login of the only person with affiliations or event registrations" do
        keep.update!(email: "chosen@example.com")
        delete_rec.user.update_columns(email: "active.login@example.com")
        create(:affiliation, person: delete_rec)

        get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)
        expect(response.body).to include("the login of the person with affiliations or event registrations")

        post dedupe_perform_people_path, params: { person_to_delete_id: delete_rec.id, person_to_keep_id: keep.id }

        expect(keep.reload.email).to eq("active.login@example.com")
      end

      it "flags each email that signs in to a login with its last login" do
        keep.user.update_columns(last_sign_in_at: Time.zone.local(2026, 10, 3, 12))

        get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)

        expect(response.body).to include("This email signs in to a login")
        expect(response.body).to include("Last logged in Oct 3, 2026", "Never logged in")
      end

      it "shows each moving login's email and status in the records list" do
        delete_rec.user.update_columns(locked_at: Time.current, welcome_instructions_sent_at: Time.zone.local(2026, 9, 1, 12))

        get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: delete_rec.id)

        expect(response.body).to include(delete_rec.user.email, "Can't log in: Locked", "Invited Sep 1, 2026")
      end
    end

    describe "when only the deleted person has a linked login" do
      let!(:keep) { create(:person, first_name: "No", last_name: "Login", email: "keeper@example.com", user: nil) }
      let!(:delete_rec) { create(:person, first_name: "Has", last_name: "Login", email: "login@example.com") }

      it "warns on the preview that the login's email becomes the primary email" do
        get dedupe_preview_people_path(
          person_to_keep_id: keep.id,
          person_to_delete_id: delete_rec.id
        )

        expect(response.body).to include("takes over the other person&#39;s login", "login@example.com")
        expect(response.body).to include(
          "On merge: becomes login@example.com (the login they take over)",
          "On merge: becomes keeper@example.com",
          "On merge: becomes the primary email"
        )
        expect(response.body).not_to include("Merge blocked")
      end

      it "makes the moved login's email the kept person's primary email" do
        post dedupe_perform_people_path, params: {
          person_to_delete_id: delete_rec.id,
          person_to_keep_id: keep.id
        }

        expect(keep.reload.email).to eq("login@example.com")
        expect(keep.email_2).to eq("keeper@example.com")
      end

      it "still combines both people's FileMaker codes" do
        keep.update!(filemaker_code: "FM-100")
        delete_rec.update!(filemaker_code: "FM-273")

        post dedupe_perform_people_path, params: {
          person_to_delete_id: delete_rec.id,
          person_to_keep_id: keep.id
        }

        expect(keep.reload.filemaker_code).to eq("FM-100, FM-273")
        expect(keep.email).to eq("login@example.com")
      end

      it "keeps an email picked in the preview as the secondary email" do
        post dedupe_perform_people_path, params: {
          person_to_delete_id: delete_rec.id,
          person_to_keep_id: keep.id,
          person_to_keep: { email: "picked@example.com" }
        }

        expect(keep.reload.email).to eq("login@example.com")
        expect(keep.email_2).to eq("picked@example.com")
      end
    end
  end

  # ============================================================
  # WORKSHOPS — dedupe wired through WorkshopsController on the
  # config-driven Dedupable pattern, matched by title.
  # ============================================================

  describe "Workshops" do
    describe "GET dedupe_index" do
      it "surfaces title-matched candidate groups for an admin" do
        sign_in admin
        create(:workshop, title: "Paper Bag Puppets")
        create(:workshop, title: "paper bag puppets")

        get dedupe_index_workshops_path

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Same title")
      end

      it "does not issue more queries as more candidates are listed" do
        sign_in admin
        create_candidate_pairs = ->(count) do
          count.times do
            title = "Mask Making #{SecureRandom.hex(4)}"
            [ title, title.upcase ].each { |workshop_title| create(:workshop, title: workshop_title, author: create(:person)) }
          end
        end
        create_candidate_pairs.call(1)
        queries_for(dedupe_index_workshops_path)
        baseline = queries_for(dedupe_index_workshops_path)

        create_candidate_pairs.call(3)

        expect(queries_for(dedupe_index_workshops_path)).to eq(baseline)
      end

      it "denies access to a regular user" do
        sign_in regular_user
        get dedupe_index_workshops_path
        expect(response).not_to have_http_status(:ok)
      end
    end

    describe "GET dedupe_preview" do
      let!(:keep_author) { create(:person, first_name: "Ada", last_name: "Keeper") }
      let!(:delete_author) { create(:person, first_name: "Ben", last_name: "Duplicate") }
      let!(:keep) { create(:workshop, title: "Keep Workshop", author: keep_author) }
      let!(:delete_rec) { create(:workshop, title: "Delete Workshop", author: delete_author) }
      before do
        sign_in admin
        create(:workshop_log, workshop: delete_rec)
      end

      it "renders the preview with a reassignment summary" do
        get dedupe_preview_workshops_path(
          workshop_to_keep_id: keep.id,
          workshop_to_delete_id: delete_rec.id
        )

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Keep Workshop", "Delete Workshop")
      end

      it "links each record's title to its edit page" do
        get dedupe_preview_workshops_path(
          workshop_to_keep_id: keep.id,
          workshop_to_delete_id: delete_rec.id
        )

        expect(response.body).to include("href=\"#{edit_workshop_path(keep)}\"")
        expect(response.body).to include("href=\"#{edit_workshop_path(delete_rec)}\"")
      end

      it "surfaces each workshop's author with a searchable picker on the kept record" do
        get dedupe_preview_workshops_path(
          workshop_to_keep_id: keep.id,
          workshop_to_delete_id: delete_rec.id
        )

        expect(response.body).to include("Author")
        expect(response.body).to include("Ada Keeper", "Ben Duplicate")
        expect(response.body).to include("[workshop_to_keep][author_id]")
        expect(response.body).to include('data-controller="remote-select"')
        expect(response.body).to include('data-remote-select-model-value="person"')
      end

      it "notes that Full name is the legacy author and Author should be a person" do
        get dedupe_preview_workshops_path(
          workshop_to_keep_id: keep.id,
          workshop_to_delete_id: delete_rec.id
        )

        expect(response.body).to include("Legacy (not referenced)")
        expect(response.body).to include("Credited author")
      end

      it "marks the legacy Full name field as deprecated" do
        get dedupe_preview_workshops_path(
          workshop_to_keep_id: keep.id,
          workshop_to_delete_id: delete_rec.id
        )

        expect(response.body).to include("Deprecated")
      end

      it "lists links and audit stamps in Links & history, and chips connected records on both sides" do
        create(:bookmark, bookmarkable: delete_rec)
        create(:bookmark, bookmarkable: keep)

        get dedupe_preview_workshops_path(
          workshop_to_keep_id: keep.id,
          workshop_to_delete_id: delete_rec.id
        )

        expect(response.body).to include("Links &amp; history", "Organization", "Created by", "Updated at")
        expect(response.body).to include("Moves to keeper", "Stays linked")
      end

      it "shows a thumbnail on the deleted workshop as moving to the keeper" do
        blob = ActiveStorage::Blob.create_before_direct_upload!(
          filename: "thumb.png", byte_size: 1, checksum: "x", content_type: "image/png"
        )
        ActiveStorage::Attachment.create!(name: "thumbnail", record: delete_rec, blob: blob)

        get dedupe_preview_workshops_path(
          workshop_to_keep_id: keep.id,
          workshop_to_delete_id: delete_rec.id
        )

        expect(response.body).to include("Attached images")
        expect(response.body).to include("Moves to keeper")
      end

      it "renders each workshop's photos and shows the deleted record's moving to the keeper" do
        blob = ActiveStorage::Blob.create_and_upload!(
          io: StringIO.new("img"), filename: "del.png", content_type: "image/png"
        )
        ActiveStorage::Attachment.create!(name: "thumbnail", record: delete_rec, blob: blob)

        get dedupe_preview_workshops_path(
          workshop_to_keep_id: keep.id,
          workshop_to_delete_id: delete_rec.id
        )

        expect(response.body).to include("Photos")
        expect(response.body).to include("active_storage/blobs")
        expect(response.body).to include("Move to the kept workshop")
      end

      it "still renders the author picker when neither workshop has a person author" do
        keep.update!(author: nil)
        delete_rec.update!(author: nil)

        get dedupe_preview_workshops_path(
          workshop_to_keep_id: keep.id,
          workshop_to_delete_id: delete_rec.id
        )

        expect(response.body).to include("[workshop_to_keep][author_id]")
        expect(response.body).to include('data-controller="remote-select"')
      end
    end

    describe "POST dedupe_perform" do
      let!(:keep) { create(:workshop, title: "Keeper Workshop") }
      let!(:delete_rec) { create(:workshop, title: "Duplicate Workshop") }
      let!(:log) { create(:workshop_log, workshop: delete_rec) }

      it "merges, reassigns FK associations, and deletes the duplicate" do
        sign_in admin

        expect {
          post dedupe_perform_workshops_path, params: {
            workshop_to_delete_id: delete_rec.id,
            workshop_to_keep_id: keep.id
          }
        }.to change(Workshop, :count).by(-1)

        expect(response).to redirect_to(dedupe_index_workshops_path)
        expect(Workshop.exists?(delete_rec.id)).to be false
        expect(log.reload.workshop_id).to eq(keep.id)
      end

      it "applies keep-field edits before merging" do
        sign_in admin

        post dedupe_perform_workshops_path, params: {
          workshop_to_delete_id: delete_rec.id,
          workshop_to_keep_id: keep.id,
          workshop_to_keep: { title: "Canonical Workshop" }
        }

        expect(keep.reload.title).to eq("Canonical Workshop")
      end

      it "denies access to a regular user and does not merge" do
        sign_in regular_user

        expect {
          post dedupe_perform_workshops_path, params: {
            workshop_to_delete_id: delete_rec.id,
            workshop_to_keep_id: keep.id
          }
        }.not_to change(Workshop, :count)
      end
    end
  end

  # ============================================================
  # EVENT REGISTRATIONS — one person registered for the same event
  # under two different Person records. Merging combines the
  # registrations only; the people stay separate.
  # ============================================================

  describe "Event registrations" do
    before { sign_in admin }

    let(:event) { create(:event) }

    def registration_for(person_attrs)
      create(:event_registration, event: event, registrant: create(:person, { user: nil }.merge(person_attrs)))
    end

    describe "GET dedupe_index" do
      it "surfaces same-event candidate groups from the duplicate finder" do
        registration_for(first_name: "Jane", last_name: "Doe", email: "jane@example.com")
        registration_for(first_name: "Jane", last_name: "Doe", email: "jane@work.com")

        get dedupe_index_event_registrations_path

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Same registrant name")
      end

      it "does not issue more queries as more candidates are listed" do
        create_candidate_pairs = ->(count) do
          count.times do
            last_name = "Dup#{SecureRandom.hex(4)}"
            2.times { create(:event_registration, event: event, registrant: create(:person, first_name: "Pat", last_name: last_name)) }
          end
        end
        create_candidate_pairs.call(1)
        queries_for(dedupe_index_event_registrations_path)
        baseline = queries_for(dedupe_index_event_registrations_path)

        create_candidate_pairs.call(3)

        expect(queries_for(dedupe_index_event_registrations_path)).to eq(baseline)
      end

      it "denies access to a regular user" do
        sign_in regular_user
        get dedupe_index_event_registrations_path
        expect(response).not_to have_http_status(:ok)
      end

      it "scopes suggestions to one event and returns the eyebrow there when opened from it" do
        registration_for(first_name: "Jane", last_name: "Doe", email: "jane@example.com")
        registration_for(first_name: "Jane", last_name: "Doe", email: "jane@work.com")
        other_event = create(:event)
        create(:event_registration, event: other_event, registrant: create(:person, first_name: "Zed", last_name: "Zed", email: "z1@example.com", user: nil))
        create(:event_registration, event: other_event, registrant: create(:person, first_name: "Zed", last_name: "Zed", email: "z2@example.com", user: nil))

        get dedupe_index_event_registrations_path(event_id: event.id)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Jane Doe")
        expect(response.body).not_to include("Zed Zed")
        expect(response.body).to include(registrants_event_path(event))
        expect(response.body).to include("Showing possible duplicate registrations for")
      end

      it "keeps the event scope on the marked-as-not-duplicates toggle" do
        NotDuplicatePair.mark!([ registration_for(first_name: "A", last_name: "A", email: "a@example.com"),
                                 registration_for(first_name: "B", last_name: "B", email: "b@example.com") ])

        get dedupe_index_event_registrations_path(event_id: event.id)

        expect(response.body).to include(CGI.escapeHTML(dedupe_index_event_registrations_path(event_id: event.id, show_marked: "1", anchor: "not-duplicates")))
      end
    end

    describe "GET dedupe_preview" do
      let!(:keep) { registration_for(first_name: "Keep", last_name: "Person", email: "keep@example.com") }
      let!(:delete_rec) { registration_for(first_name: "Kepe", last_name: "Persson", email: "keep@example.com") }
      before { create(:event_attendance_time_entry, event_registration: delete_rec) }

      it "renders the preview with a reassignment summary" do
        get dedupe_preview_event_registrations_path(
          event_registration_to_keep_id: keep.id,
          event_registration_to_delete_id: delete_rec.id
        )

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Connected records that will move")
      end

      it "notes that a merge across different registrants keeps the people separate" do
        get dedupe_preview_event_registrations_path(
          event_registration_to_keep_id: keep.id,
          event_registration_to_delete_id: delete_rec.id
        )

        expect(response.body).to include("different registrants")
        expect(response.body).to include("(##{keep.registrant.id}) vs", "(##{delete_rec.registrant.id}))")
        expect(response.body).not_to include("Merge blocked")
      end
    end

    describe "POST dedupe_perform" do
      let!(:keep) { registration_for(first_name: "Keeper", last_name: "Person", email: "dupe@example.com") }
      let!(:delete_rec) { registration_for(first_name: "Keepr", last_name: "Persn", email: "dupe@example.com") }
      let!(:time_entry) { create(:event_attendance_time_entry, event_registration: delete_rec) }

      it "merges, reassigns child records, and deletes the duplicate" do
        expect {
          post dedupe_perform_event_registrations_path, params: {
            event_registration_to_delete_id: delete_rec.id,
            event_registration_to_keep_id: keep.id
          }
        }.to change(EventRegistration, :count).by(-1)

        expect(response).to redirect_to(dedupe_index_event_registrations_path)
        expect(EventRegistration.exists?(delete_rec.id)).to be false
        expect(time_entry.reload.event_registration_id).to eq(keep.id)
      end

      it "applies keep-field edits before merging" do
        post dedupe_perform_event_registrations_path, params: {
          event_registration_to_delete_id: delete_rec.id,
          event_registration_to_keep_id: keep.id,
          event_registration_to_keep: { fee_note: "Canonical registration" }
        }

        expect(keep.reload.fee_note).to eq("Canonical registration")
      end

      it "moves the deleted registration's scholarship onto the keeper and re-credits it to the kept registrant" do
        scholarship = create(:scholarship, recipient: delete_rec.registrant, amount_cents: 1_000)
        create(:allocation, source: scholarship, allocatable: delete_rec, amount: 1_000)

        post dedupe_perform_event_registrations_path, params: {
          event_registration_to_delete_id: delete_rec.id,
          event_registration_to_keep_id: keep.id
        }

        expect(keep.reload.scholarships).to include(scholarship)
        expect(scholarship.reload.recipient).to eq(keep.registrant)
      end

      it "moves the deleted registration's CE registration onto the keeper" do
        ce = create(:continuing_education_registration, event_registration: delete_rec)

        post dedupe_perform_event_registrations_path, params: {
          event_registration_to_delete_id: delete_rec.id,
          event_registration_to_keep_id: keep.id
        }

        expect(ce.reload.event_registration_id).to eq(keep.id)
      end

      it "denies access to a regular user and does not merge" do
        sign_in regular_user

        expect {
          post dedupe_perform_event_registrations_path, params: {
            event_registration_to_delete_id: delete_rec.id,
            event_registration_to_keep_id: keep.id
          }
        }.not_to change(EventRegistration, :count)
      end
    end
  end

  # ============================================================
  # USERS — merging two logins of one person
  # ============================================================

  describe "Users" do
    let(:person) { create(:person, first_name: "Jane", last_name: "Doe", user: nil) }
    let!(:keep) { create(:user, person: person, email: "jane.keep@example.com", updated_at: 1.hour.ago) }
    let!(:delete_rec) { create(:user, person: person, email: "jane.old@example.com", updated_at: 1.week.ago) }

    before { sign_in admin }

    describe "GET dedupe_index" do
      it "lists logins that share a person, labelled by email" do
        get dedupe_index_users_path

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Same person", "jane.keep@example.com", "jane.old@example.com")
      end

      it "does not issue more queries as more candidates are listed" do
        create_candidate_pairs = ->(count) do
          count.times do
            shared = create(:person, user: nil)
            2.times { create(:user, person: shared) }
          end
        end
        queries_for(dedupe_index_users_path)
        baseline = queries_for(dedupe_index_users_path)

        create_candidate_pairs.call(3)

        expect(queries_for(dedupe_index_users_path)).to eq(baseline)
      end

      it "searches every login and shows a login's status in the suggestions" do
        delete_rec.update_columns(confirmed_at: nil)

        get dedupe_index_users_path

        expect(response.body).to include('data-remote-select-model-value="user_any_status_dedupe"')
        expect(response.body).to include("Unconfirmed")
      end

      it "denies access to a regular user" do
        sign_in regular_user

        get dedupe_index_users_path
        expect(response).to redirect_to(root_path)
      end
    end

    describe "GET dedupe_preview" do
      it "compares the logins and warns which email stops signing in" do
        get dedupe_preview_users_path(user_to_keep_id: keep.id, user_to_delete_id: delete_rec.id)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Last sign in at", "Sign in count")
        expect(response.body).to include("Signing in as jane.old@example.com stops working")
        expect(response.body).not_to include("Merge blocked")
      end

      it "shows a pending email change that moves to the kept login" do
        delete_rec.update_columns(unconfirmed_email: "jane.new@example.com")

        get dedupe_preview_users_path(user_to_keep_id: keep.id, user_to_delete_id: delete_rec.id)

        page_text = Nokogiri::HTML(response.body).text.squish
        expect(page_text).to include("Pending email change jane.new@example.com Moves to keeper")
      end

      it "marks a pending email change dropped when the kept login has its own" do
        keep.update_columns(unconfirmed_email: "jane.mine@example.com")
        delete_rec.update_columns(unconfirmed_email: "jane.new@example.com")

        get dedupe_preview_users_path(user_to_keep_id: keep.id, user_to_delete_id: delete_rec.id)

        page_text = Nokogiri::HTML(response.body).text.squish
        expect(page_text).to include("Pending email change jane.new@example.com Will be dropped")
      end

      it "blocks merging logins that belong to different people" do
        delete_rec.update!(person: create(:person, first_name: "Other", last_name: "Human", user: nil))

        get dedupe_preview_users_path(user_to_keep_id: keep.id, user_to_delete_id: delete_rec.id)

        expect(response.body).to include("Merge blocked", "Merge the people first")
      end

      it "blocks merging away the admin's own login" do
        get dedupe_preview_users_path(user_to_keep_id: keep.id, user_to_delete_id: admin.id)

        expect(response.body).to include("Merge blocked", "can&#39;t merge away your own login")
      end
    end

    describe "PATCH dedupe_update_keep" do
      it "ignores columns the preview doesn't offer for editing" do
        patch dedupe_update_keep_users_path, params: { id: keep.id, user_to_keep: { notes: "Merged", super_user: "1" } }

        expect(response).to have_http_status(:ok)
        expect(keep.reload.notes).to eq("Merged")
        expect(keep.super_user).to be(false)
      end
    end

    describe "POST dedupe_perform" do
      it "hands the deleted login's pending email change to the keeper" do
        delete_rec.update_columns(unconfirmed_email: "jane.new@example.com", confirmation_token: "jane-token")

        post dedupe_perform_users_path, params: { user_to_delete_id: delete_rec.id, user_to_keep_id: keep.id }

        expect(keep.reload).to have_attributes(unconfirmed_email: "jane.new@example.com", confirmation_token: "jane-token")
      end

      it "moves the deleted login's records and history onto the keeper" do
        bookmark = create(:bookmark, user: delete_rec)
        grant = create(:grant, created_by: delete_rec)
        event = create(:ahoy_event, user_id: delete_rec.id)
        version = PaperTrail::Version.create!(event: "update", item_type: "Payment", item_id: 1, whodunnit: delete_rec.id.to_s)

        expect {
          post dedupe_perform_users_path, params: { user_to_delete_id: delete_rec.id, user_to_keep_id: keep.id }
        }.to change(User, :count).by(-1)

        expect(response).to redirect_to(dedupe_index_users_path)
        expect(bookmark.reload.user_id).to eq(keep.id)
        expect(grant.reload.created_by_id).to eq(keep.id)
        expect(event.reload.user_id).to eq(keep.id)
        expect(version.reload.whodunnit).to eq(keep.id.to_s)
        expect(person.reload.user).to eq(keep)
      end

      it "hands the person to a kept login that had none" do
        keep.update_columns(person_id: nil)

        post dedupe_perform_users_path, params: { user_to_delete_id: delete_rec.id, user_to_keep_id: keep.id }

        expect(keep.reload.person).to eq(person)
      end

      it "keeps the deleted login's password hash out of the tracked event" do
        expect(Analytics::AhoyTracker).to receive(:track_event).with(anything, "dedupe.user", hash_including(
          deleted_record: hash_including("encrypted_password" => "[FILTERED]", "email" => "jane.old@example.com")
        ))

        post dedupe_perform_users_path, params: { user_to_delete_id: delete_rec.id, user_to_keep_id: keep.id }
      end

      it "refuses to merge logins that belong to different people" do
        delete_rec.update!(person: create(:person, user: nil))

        expect {
          post dedupe_perform_users_path, params: { user_to_delete_id: delete_rec.id, user_to_keep_id: keep.id }
        }.not_to change(User, :count)
      end
    end
  end
end
