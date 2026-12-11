require 'rails_helper'

RSpec.describe "/users", type: :request do
  let(:admin)        { create(:user, :admin) }
  let(:regular_user) { create(:user) }

  let(:valid_attributes) do
    {
      email: "jane.doe@example.com",
      password: "Password123!",
      password_confirmation: "Password123!",
      confirmed_at: Time.current
    }
  end

  let(:invalid_attributes) do
    {
      email: "invalid_email", # assuming format validation exists
      password: "short",
      password_confirmation: "different"
    }
  end

  let(:new_attributes) do
    { email: "rosa.doe@example.com" }
  end

  # ---------------------------------------
  # INDEX
  # ---------------------------------------
  describe "GET /index" do
    context "as admin" do
      before do
        sign_in admin
        create_list(:user, 2)
      end

      it "renders successfully" do
        get users_url
        expect(response).to be_successful
      end

      it "renders the lazy results frame, including an account with no linked person" do
        create(:user, person: nil)

        get users_url, headers: { "Turbo-Frame" => "users_results" }

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("users_results")
      end

      it "links each email to the user's show page, with no Edit or View buttons" do
        user = create(:user, :no_basic, email: "row-link@example.com")

        get users_url(search: "row-link"), headers: { "Turbo-Frame" => "users_results" }

        expect(response.body).to include(%(href="#{user_path(user)}?))
        expect(response.body).not_to include(edit_user_path(user))
        expect(response.body).not_to include(">View</a>")
      end

      it "carries the list's filters on row links and highlights the row a user returns to" do
        user = create(:user, email: "return-row@example.com")

        get users_url(search: "return-row", page: 1, highlight: user.id), headers: { "Turbo-Frame" => "users_results" }

        expect(response.body).to include(%(id="user_row_#{user.id}"), "ring-yellow-500", "reveal-section")
        expect(response.body).to include(user_path(user, page: 1, search: "return-row", return_to: "users", highlight: user.id).gsub("&", "&amp;"))
      end

      it "keeps the red lock in Access for locked accounts, not unconfirmed ones" do
        unconfirmed = create(:user, :unconfirmed, email: "access-unconfirmed@example.com")
        locked = create(:user, :locked, email: "access-locked@example.com")

        get users_url(search: "access-"), headers: { "Turbo-Frame" => "users_results" }

        rows = Nokogiri::HTML(response.body).css("tr[id]").index_by { |row| row["id"] }
        expect(rows["user_row_#{unconfirmed.id}"].css(".fa-lock")).to be_empty
        expect(rows["user_row_#{unconfirmed.id}"].text).to include("--")
        expect(rows["user_row_#{locked.id}"].css(".fa-lock")).not_to be_empty
      end

      it "offers an invite to a super user without basic access, and a check once invited" do
        uninvited_admin = create(:user, :admin, :no_basic, email: "admin-uninvited@example.com")
        invited_admin = create(:user, :admin, email: "admin-invited@example.com")
        AccountRoles.grant!(invited_admin, :basic)

        get users_url(search: "admin-"), headers: { "Turbo-Frame" => "users_results" }

        rows = Nokogiri::HTML(response.body).css("tr[id]").index_by { |row| row["id"] }
        expect(rows["user_row_#{uninvited_admin.id}"].text).to include("Send invite")
        expect(rows["user_row_#{invited_admin.id}"].css(".fa-check-circle")).not_to be_empty
        expect(rows["user_row_#{invited_admin.id}"].text).not_to include("Send invite")
      end

      it "shows a revoked account with a re-invite action" do
        revoked = create(:user, email: "revoked@example.com")
        AccountRoles.grant!(revoked, :basic)
        AccountRoles.end!(revoked, :basic, reason: "revoked")

        get users_url(search: "revoked@"), headers: { "Turbo-Frame" => "users_results" }

        expect(response.body).to include("Revoked", "Re-invite")
      end

      it "links the email, person and admin cells to the user's show page" do
        user = create(:user, :admin, email: "cells@example.com")

        get users_url(search: "cells@"), headers: { "Turbo-Frame" => "users_results" }

        cells = Nokogiri::HTML(response.body).css("td a[href^='#{user_path(user)}?']")
        expect(cells.size).to be >= 2
      end

      it "sorts by a column and offers the reverse direction" do
        create(:user, email: "aaa-sort@example.com")
        create(:user, email: "zzz-sort@example.com")

        get users_url(sort: "email", direction: "asc", search: "sort@example"), headers: { "Turbo-Frame" => "users_results" }

        text = Nokogiri::HTML(response.body).text
        expect(text.index("aaa-sort@example.com")).to be < text.index("zzz-sort@example.com")
        expect(response.body).to include("direction=desc&amp;search=sort%40example&amp;sort=email")
      end

      it "marks the active sort on the small-screen sort strip" do
        get users_url(sort: "email", direction: "asc"), headers: { "Turbo-Frame" => "users_results" }

        active = Capybara.string(response.body).find("a[aria-current='true']")
        expect(active).to have_text("Email")
        expect(active).to have_css("i.fa-arrow-up")
      end

      it "sorts by person alongside a search" do
        get users_url(sort: "person", search: "example"), headers: { "Turbo-Frame" => "users_results" }

        expect(response).to have_http_status(:ok)
      end

      it "renders cards for small screens alongside the table" do
        create(:user, email: "card-user@example.com")

        get users_url, headers: { "Turbo-Frame" => "users_results" }

        page = Nokogiri::HTML(response.body)
        expect(page.css("div.lg\\:hidden li").text).to include("card-user@example.com")
        expect(page.css("div.lg\\:block table tbody").text).to include("card-user@example.com")
      end

      it "ignores an unknown sort" do
        get users_url(sort: "encrypted_password"), headers: { "Turbo-Frame" => "users_results" }

        expect(response).to have_http_status(:ok)
      end

      it "filters by confirmation and keeps it on the sort links" do
        create(:user, email: "pending-user@example.com", confirmed_at: nil)
        create(:user, email: "settled-user@example.com")

        get users_url(confirmed: "false"), headers: { "Turbo-Frame" => "users_results" }

        text = Nokogiri::HTML(response.body).text
        expect(text).to include("pending-user@example.com")
        expect(text).not_to include("settled-user@example.com")
        expect(response.body).to include("confirmed=false")
      end

      it "filters by legacy inactive accounts" do
        create(:user, email: "dormant@example.com", inactive: true)
        create(:user, email: "running@example.com")

        get users_url(inactive: "true"), headers: { "Turbo-Frame" => "users_results" }

        text = Nokogiri::HTML(response.body).text
        expect(text).to include("dormant@example.com")
        expect(text).not_to include("running@example.com")
      end

      it "filters by locked accounts" do
        create(:user, email: "sealed@example.com", locked_at: Time.current)
        create(:user, email: "open@example.com")

        get users_url(locked: "true"), headers: { "Turbo-Frame" => "users_results" }

        text = Nokogiri::HTML(response.body).text
        expect(text).to include("sealed@example.com")
        expect(text).not_to include("open@example.com")
      end
    end

    context "as regular_user" do
      before { sign_in regular_user }

      it "redirects to root" do
        get users_url
        expect(response).to redirect_to(root_path)
      end
    end

    context "as guest" do
      it "redirects to new user session path" do
        get users_url
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  # ---------------------------------------
  # SHOW
  # ---------------------------------------
  describe "GET /show" do
    let(:user) { create(:user) }

    context "as admin" do
      before do
        sign_in admin
      end

      it "renders successfully" do
        get user_url(user)
        expect(response).to be_successful
      end

      it "flags a linked person whose email differs from the login" do
        person = create(:person)
        person.update_columns(email: "stale@example.com")

        get user_url(person.user)

        note = Nokogiri::HTML(response.body).at_css("[data-person-email]")
        expect(note.text).to include("Person email differs:", "stale@example.com")
        expect(note.at_css("a")["href"]).to eq(edit_person_path(person, admin: true, anchor: "emails"))
      end

      it "leaves the email flag off when the person matches the login" do
        get user_url(create(:person).user)

        expect(Nokogiri::HTML(response.body).at_css("[data-person-email]")).to be_nil
      end

      it "labels an admin, locked account with chips beside the email" do
        user.update_columns(super_user: true, locked_at: Time.current)

        get user_url(user)

        expect(response.body).to include("fa-user-shield", "Admin", "fa-lock", "Locked")
      end

      it "offers Send email invite on the timeline for an account that was never invited" do
        never_invited = create(:user, :no_basic, confirmed_at: nil, welcome_instructions_sent_at: nil)

        get user_url(never_invited)

        html = Nokogiri::HTML(response.body)
        expect(html.css("ol form[action^='#{send_invite_user_path(never_invited)}'] button").map(&:text)).to eq([ "Send email invite" ])
      end

      it "offers Revoke all access on the timeline for an account with access" do
        AccountRoles.grant!(user, :basic)

        get user_url(user)

        expect(Nokogiri::HTML(response.body).css("ol form button").map(&:text)).to include("Revoke all access")
      end

      it "offers Confirm or resend email under an unconfirmed step" do
        user.update_columns(confirmed_at: nil, welcome_instructions_sent_at: 1.day.ago)

        get user_url(user)

        expect(response.body).to include(confirm_email_manual_user_path(user), "Confirm or resend email")
      end

      it "offers Unlock on a locked account" do
        user.update_columns(locked_at: Time.current)

        get user_url(user)

        buttons = Nokogiri::HTML(response.body).css("ol form button").map(&:text)
        expect(buttons).to include("Unlock account")
        expect(buttons).not_to include("Send reset password email")
      end

      it "shows the account progress timeline" do
        user.update_columns(current_sign_in_at: Time.zone.local(2026, 11, 20, 12))

        get user_url(user)

        expect(response.body).to include("Account progress", "Current login", "Nov 20, 2026")
      end

      it "sends the Users link back to the filtered list at the row when opened from it" do
        get user_url(user, return_to: "users", search: "abc", page: 2, highlight: user.id)

        expect(response.body).to include("fa-arrow-left")
        expect(response.body).to include(users_path(highlight: user.id, page: 2, search: "abc", anchor: "user_row_#{user.id}").gsub("&", "&amp;"))
      end

      it "shows each account activity change as before and after" do
        create(:ahoy_event, name: "update.user", user: admin,
               properties: { resource_type: "User", resource_id: user.id, record_type: "User", record_id: user.id,
                             changes: { first_name: { before: "Sam", after: "Samantha" } } })

        get user_url(user, section: "account_activity"), headers: { "Turbo-Frame" => "account_activity_section" }

        expect(response.body).to include("First name:", "line-through", "&rarr;")
      end

      it "hides Update rows that only repeat an account event, keeping other edits" do
        props = { resource_type: "User", resource_id: user.id }
        create(:ahoy_event, name: "update.user", user: admin, properties: props.merge(changes: { locked_at: { before: nil, after: "2026-11-28T17:44:09-08:00" }, updated_by_id: { before: nil, after: admin.id } }))
        create(:ahoy_event, name: "update.user", user: admin, properties: props.merge(changes: { first_name: { before: "Sam", after: "Samantha" } }))
        create(:ahoy_event, name: "auth.account_locked", user: admin, properties: props.merge(record_type: "User", record_id: user.id))

        get user_url(user, section: "account_activity"), headers: { "Turbo-Frame" => "account_activity_section" }

        expect(response.body).to include("Account Locked", "Samantha")
        expect(response.body).not_to include("Locked at:")
      end
    end

    context "as regular_user" do
      before { sign_in regular_user }

      it "redirects to root" do
        get user_url(user)
        expect(response).to redirect_to(root_path)
      end
    end

    context "as guest" do
      it "redirects to new user session path" do
        get user_url(user)
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  # ---------------------------------------
  # NEW
  # ---------------------------------------
  describe "GET /new" do
    context "as admin" do
      before { sign_in admin }

      it "renders successfully" do
        get new_user_url
        expect(response).to be_successful
      end
    end

    context "as regular_user" do
      before { sign_in regular_user }

      it "redirects to root" do
        get new_user_url
        expect(response).to redirect_to(root_path)
      end
    end

    context "as guest" do
      it "redirects to new user session path" do
        get new_user_url
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  # ---------------------------------------
  # EDIT
  # ---------------------------------------
  describe "GET /edit" do
    let(:user) { create(:user) }

    context "as admin" do
      before { sign_in admin }

      it "renders successfully" do
        get edit_user_url(user)
        expect(response).to be_successful
      end
    end

    context "as regular_user" do
      before { sign_in regular_user }

      it "redirects to root" do
        get edit_user_url(user)
        expect(response).to redirect_to(root_path)
      end
    end

    context "as guest" do
      it "redirects to new user session path" do
        get edit_user_url(user)
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  # ---------------------------------------
  # CREATE
  # ---------------------------------------
  describe "POST /create" do
    context "as admin" do
      before { sign_in admin }

      context "with valid parameters" do
        it "creates a new User" do
          expect {
            post users_url, params: { user: valid_attributes }
          }.to change(User, :count).by(1)
        end

        it "redirects to the created user" do
          post users_url, params: { user: valid_attributes }
          expect(response).to redirect_to(user_url(User.last))
        end

        it "grants basic access when the account is created as an admin" do
          post users_url, params: { user: valid_attributes.merge(super_user: "1") }

          expect(User.last.has_role?(:basic)).to be(true)
        end
      end

      context "with invalid parameters" do
        it "does not create a user" do
          expect {
            post users_url, params: { user: invalid_attributes }
          }.not_to change(User, :count)
        end

        it "returns 422" do
          post users_url, params: { user: invalid_attributes }
          expect(response).to have_http_status(:unprocessable_content)
        end
      end
    end

    context "as regular_user" do
      before { sign_in regular_user }

      it "redirects to root" do
        post users_url, params: { user: valid_attributes }
        expect(response).to redirect_to(root_path)
      end
    end

    context "as guest" do
      it "redirects to new user session path" do
        post users_url, params: { user: valid_attributes }
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  # ---------------------------------------
  # UPDATE
  # ---------------------------------------
  describe "PATCH /update" do
    let(:user) { create(:user) }

    context "as admin" do
      before { sign_in admin }

      context "with valid parameters" do
        it "updates the user" do
          patch user_url(user), params: { user: new_attributes }
          user.reload
          expect(user.email).not_to eq(new_attributes[:email]) # bc confirmable hasn't gone through yet
          expect(user.unconfirmed_email).to eq(new_attributes[:email])
        end

        it "redirects to email change interstitial when email changes" do
          patch user_url(user), params: { user: new_attributes }
          expect(response).to redirect_to(confirm_email_change_user_path(user))
        end

        it "redirects to the updated user when email does not change" do
          patch user_url(user), params: { user: { time_zone: "Eastern Time (US & Canada)" } }
          expect(response).to redirect_to(user_url(user))
        end

        it "permits and updates time_zone" do
          user = User.create! valid_attributes
          patch user_url(user), params: { user: { time_zone: "Eastern Time (US & Canada)" } }
          user.reload
          expect(user.time_zone).to eq("Eastern Time (US & Canada)")
        end

        it "grants basic access when the account is made an admin" do
          patch user_url(user), params: { user: { super_user: "1" } }

          expect(user.reload.has_role?(:basic)).to be(true)
        end
      end

      context "with invalid parameters" do
        it "returns 422" do
          patch user_url(user), params: { user: invalid_attributes }
          expect(response).to have_http_status(:unprocessable_content)
        end
      end
    end

    context "as regular_user" do
      before { sign_in regular_user }

      it "redirects to root" do
        patch user_url(user), params: { user: { email: "hack@example.com" } }
        expect(response).to redirect_to(root_path)
      end
    end

    context "as guest" do
      it "redirects to new user session path" do
        patch user_url(user), params: { user: { email: "hack@example.com" } }
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  # ---------------------------------------
  # DESTROY
  # ---------------------------------------
  describe "DELETE /destroy" do
    let!(:user) { create(:user) }

    context "as admin" do
      before { sign_in admin }

      it "destroys the user" do
        expect {
          delete user_url(user)
        }.to change(User, :count).by(-1)
      end

      it "redirects to index" do
        delete user_url(user)
        expect(response).to redirect_to(users_url)
      end

      it "does not destroy a user with created records and shows alert" do
        create(:workshop, created_by: user)
        expect {
          delete user_url(user)
        }.not_to change(User, :count)
        expect(response).to redirect_to(user_url(user))
        expect(flash[:alert]).to be_present
      end
    end

    context "as regular_user" do
      before { sign_in regular_user }

      it "does not destroy user" do
        expect {
          delete user_url(user)
        }.not_to change(User, :count)
      end

      it "redirects to root" do
        delete user_url(user)
        expect(response).to redirect_to(root_path)
      end
    end

    context "as guest" do
      it "does not destroy user" do
        expect {
          delete user_url(user)
        }.not_to change(User, :count)
      end

      it "redirects to new user session path" do
        delete user_url(user)
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  # ---------------------------------------
  # TOGGLE LOCK
  # ---------------------------------------
  describe "POST /toggle_lock_status" do
    let(:user) { create(:user) }

    context "as admin" do
      before { sign_in admin }

      it "locks user" do
        post toggle_lock_status_user_url(user)
        user.reload
        expect(user.locked_at).not_to be_nil
        expect(flash[:notice]).to eq("User has been locked.")
      end

      it "unlocks user" do
        user.update!(locked_at: Time.current)
        post toggle_lock_status_user_url(user)
        user.reload
        expect(user.locked_at).to be_nil
        expect(user.failed_attempts).to eq(0)
      end

      it "redirects to the user's show page" do
        post toggle_lock_status_user_url(user)
        expect(response).to redirect_to(user_path(user))
      end

      it "reloads user show after unlocking from its timeline, even for a Turbo request" do
        user.update_columns(locked_at: Time.current)
        post toggle_lock_status_user_url(user, return_to: "user"), headers: { "Accept" => "text/vnd.turbo-stream.html, text/html" }
        expect(response).to redirect_to(user_path(user))
        expect(response).to have_http_status(:see_other)
      end

      it "records the admin who locked the account as updated_by" do
        user.update_columns(updated_by_id: create(:user, :admin).id)
        post toggle_lock_status_user_url(user)
        expect(user.reload.updated_by).to eq(admin)
      end

      it "records the admin who unlocked the account as updated_by" do
        user.update_columns(locked_at: Time.current, updated_by_id: create(:user, :admin).id)
        post toggle_lock_status_user_url(user)
        expect(user.reload.updated_by).to eq(admin)
      end
    end

    context "as regular_user" do
      before { sign_in regular_user }
      it "does not change lock status" do
        original = user.locked_at
        post toggle_lock_status_user_url(user)
        user.reload
        expect(user.locked_at).to eq(original)
        expect(response).to redirect_to(root_path)
      end
    end

    context "as guest" do
      it "does not change lock status" do
        original = user.locked_at
        post toggle_lock_status_user_url(user)
        user.reload
        expect(user.locked_at).to eq(original)
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  # ---------------------------------------
  # CONFIRM EMAIL
  # ---------------------------------------
  describe "POST /confirm_email" do
    let(:user) { create(:user, confirmed_at: nil) }

    context "as admin" do
      before { sign_in admin }

      it "confirms email" do
        post confirm_email_user_url(user)
        user.reload
        expect(user.confirmed_at).not_to be_nil
        expect(flash[:notice]).to eq("Email has been manually confirmed.")
        expect(response).to redirect_to(user_path(user))
      end

      it "records the admin who confirmed the email as updated_by" do
        user.update_columns(updated_by_id: create(:user, :admin).id)
        post confirm_email_user_url(user)
        expect(user.reload.updated_by).to eq(admin)
      end
    end

    context "as regular_user" do
      before { sign_in regular_user }

      it "does not confirm email and redirects to root" do
        post confirm_email_user_url(user)
        user.reload
        expect(user.confirmed_at).to be_nil
        expect(response).to redirect_to(root_path)
      end
    end

    context "as guest" do
      it "does not confirm email and redirects to new user session path" do
        post confirm_email_user_url(user)
        user.reload
        expect(user.confirmed_at).to be_nil
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  # ---------------------------------------
  # EMAIL CHANGE INTERSTITIAL
  # ---------------------------------------
  describe "GET /confirm_email_change" do
    let(:user) { create(:user) }

    context "as admin" do
      before { sign_in admin }

      it "renders the email change interstitial" do
        user.update_columns(unconfirmed_email: "new@example.com")
        get confirm_email_change_user_path(user)
        expect(response).to have_http_status(:success)
      end

      it "offers Continue as the only way forward, with sending decided by the checkbox" do
        user.update_columns(unconfirmed_email: "new@example.com")
        get confirm_email_change_user_path(user)
        page = Capybara.string(response.body)
        expect(page).to have_checked_field("Send confirmation email")
        expect(page).to have_button("Continue")
        expect(page).to have_no_link("Skip")
      end
    end

    context "as regular_user" do
      before { sign_in regular_user }

      it "redirects to root" do
        get confirm_email_change_user_path(user)
        expect(response).to redirect_to(root_path)
      end
    end
  end

  describe "POST /process_email_change" do
    let(:user) { create(:user) }

    context "as admin" do
      before do
        sign_in admin
        user.update_columns(unconfirmed_email: "new@example.com")
      end

      it "sends confirmation email when selected" do
        post process_email_change_user_path(user), params: { send_confirmation: "1" }
        expect(response).to redirect_to(user_path(user))
        expect(flash[:notice]).to include("confirmation email has been sent")
      end

      it "skips confirmation email when not selected" do
        post process_email_change_user_path(user)
        expect(response).to redirect_to(user_path(user))
        expect(flash[:notice]).to eq("User was successfully updated.")
      end
    end

    context "as regular_user" do
      before { sign_in regular_user }

      it "redirects to root" do
        post process_email_change_user_path(user)
        expect(response).to redirect_to(root_path)
      end
    end
  end

  # ---------------------------------------
  # MANUAL EMAIL CONFIRMATION INTERSTITIAL
  # ---------------------------------------
  describe "GET /confirm_email_manual" do
    let(:user) { create(:user, confirmed_at: nil) }

    context "as admin" do
      before { sign_in admin }

      it "renders the manual confirmation interstitial" do
        get confirm_email_manual_user_path(user)
        expect(response).to have_http_status(:success)
      end
    end

    context "as regular_user" do
      before { sign_in regular_user }

      it "redirects to root" do
        get confirm_email_manual_user_path(user)
        expect(response).to redirect_to(root_path)
      end
    end
  end

  describe "POST /process_email_manual" do
    let(:user) { create(:user, confirmed_at: nil) }

    context "as admin" do
      before { sign_in admin }

      it "manually confirms email" do
        post process_email_manual_user_path(user), params: { confirm_action: "confirm" }
        user.reload
        expect(user.confirmed_at).not_to be_nil
        expect(flash[:notice]).to include("manually confirmed")
      end

      it "resends confirmation email" do
        post process_email_manual_user_path(user), params: { confirm_action: "resend" }
        expect(response).to redirect_to(user_path(user))
        expect(flash[:notice]).to include("Confirmation email has been resent")
      end
    end

    context "as regular_user" do
      before { sign_in regular_user }

      it "redirects to root" do
        post process_email_manual_user_path(user), params: { confirm_action: "confirm" }
        expect(response).to redirect_to(root_path)
      end
    end
  end

  # ---------------------------------------
  # SEND INVITATION
  # ---------------------------------------
  describe "POST /send_invite" do
    let(:user) { create(:user, :no_basic, confirmed_at: nil) }

    context "as admin" do
      before { sign_in admin }

      it "grants basic and issues a sign-in code" do
        post send_invite_user_url(user)

        user.reload
        expect(user.has_role?(:basic)).to be(true)
        expect(user.passwordless_tokens.available.count).to eq(1)
        expect(user.roles.find_by(role: "basic").created_by).to eq(admin)
      end

      it "sends the invite email" do
        expect {
          post send_invite_user_url(user)
        }.to have_enqueued_mail(PasswordlessMailer, :sign_in)
      end

      it "redirects with notice" do
        post send_invite_user_url(user)
        expect(flash[:notice]).to include("Invitation sent")
        expect(response).to redirect_to(users_path)
      end

      it "returns to the user's show page when invited from its timeline" do
        post send_invite_user_url(user, return_to: "user")
        expect(response).to redirect_to(user_path(user))
      end

      it "returns to the form submissions index with the row highlighted when invited from there" do
        submission = create(:form_submission)
        post send_invite_user_url(user, return_to: "form_submissions", form_submission_id: submission.id)

        expect(response).to redirect_to(
          form_submissions_path(highlight: submission.id, anchor: "form-submission-row-#{submission.id}")
        )
      end

      it "refuses to invite an account that already has access" do
        AccountRoles.grant!(user, :basic)

        expect {
          post send_invite_user_url(user)
        }.not_to have_enqueued_mail(PasswordlessMailer, :sign_in)
        expect(flash[:notice]).to include("already has access")
      end

      it "invites a super user who has no basic access" do
        super_user = create(:user, :no_basic, super_user: true)

        expect {
          post send_invite_user_url(super_user)
        }.to have_enqueued_mail(PasswordlessMailer, :sign_in)

        expect(super_user.reload.has_role?(:basic)).to be(true)
      end
    end

    context "as regular_user" do
      before { sign_in regular_user }

      it "does not grant access and redirects to root" do
        post send_invite_user_url(user)
        user.reload
        expect(user.has_role?(:basic)).to be(false)
        expect(response).to redirect_to(root_path)
      end
    end

    context "as guest" do
      it "does not grant access and redirects to sign in" do
        post send_invite_user_url(user)
        user.reload
        expect(user.has_role?(:basic)).to be(false)
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  # ---------------------------------------
  # REVOKE ACCESS
  # ---------------------------------------
  describe "POST /revoke_access" do
    let(:user) { create(:user) }

    context "as admin" do
      before { sign_in admin }

      it "ends all access" do
        AccountRoles.grant!(user, :basic)
        AccountRoles.grant!(user, :member)

        post revoke_access_user_url(user)

        expect(user.reload.roles.active).to be_empty
        expect(response).to redirect_to(user_path(user))
      end

      it "revokes a super user's access and clears the admin flag" do
        super_user = create(:user, super_user: true)
        AccountRoles.grant!(super_user, :basic)

        post revoke_access_user_url(super_user)

        super_user.reload
        expect(super_user.roles.active).to be_empty
        expect(super_user.super_user?).to be(false)
        expect(response).to redirect_to(user_path(super_user))
      end
    end

    context "as regular_user" do
      before { sign_in regular_user }

      it "redirects to root" do
        post revoke_access_user_url(user)
        expect(response).to redirect_to(root_path)
      end
    end

    context "as guest" do
      it "redirects to new user session path" do
        post revoke_access_user_url(user)
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  # ---------------------------------------
  # CHANGE PASSWORD
  # ---------------------------------------
  describe "POST /update_password" do
    let(:user) { create(:user) }

    before do
      AccountRoles.grant!(user, :basic)
      sign_in user
    end

    it "changes the password without the current one" do
      post update_password_path,
           params: { user: { password: "newpassword", password_confirmation: "newpassword" } }

      expect(response).to redirect_to(root_path)
      expect(user.reload.valid_password?("newpassword")).to be(true)
    end

    it "keeps the old password when the confirmation does not match" do
      post update_password_path,
           params: { user: { password: "newpassword", password_confirmation: "different" } }

      expect(response).to have_http_status(:ok)
      expect(user.reload.valid_password?("MyString")).to be(true)
    end
  end
end
