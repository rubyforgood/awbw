require "rails_helper"

RSpec.describe "User roles", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:turbo_headers) { { "Accept" => "text/vnd.turbo-stream.html" } }

  describe "DELETE /users/:user_id/roles/:role" do
    context "as an admin" do
      before { sign_in admin }

      it "removes basic access" do
        target = create(:user)

        delete user_role_path(target, role: "basic")

        expect(response).to redirect_to(user_path(target))
        expect(target.reload).not_to be_basic_access
      end

      it "keeps basic access while the account has higher access" do
        target = create(:user, :admin)

        delete user_role_path(target, role: "basic")

        expect(target.reload).to be_basic_access
        expect(flash[:notice]).to include("higher access")
      end

      it "removes super admin and any super admin role" do
        target = create(:user, :admin)
        AccountRoles.grant!(target, :super_admin)

        delete user_role_path(target, role: "super_admin")

        target.reload
        expect(target).not_to be_super_user
        expect(target.has_role?(:super_admin)).to be(false)
      end

      it "re-enables the basic toggle by replacing the panel" do
        target = create(:user, :admin)

        delete user_role_path(target, role: "super_admin"), headers: turbo_headers

        expect(response.media_type).to eq("text/vnd.turbo-stream.html")
        expect(response.body).to include('target="user_roles_panel"')
        expect(response.body).not_to include("Included with higher access")
      end
    end

    context "as a regular user" do
      it "does not remove access" do
        sign_in create(:user)
        target = create(:user)

        delete user_role_path(target, role: "basic")

        expect(response).to redirect_to(root_path)
        expect(target.reload).to be_basic_access
      end
    end
  end

  describe "PATCH /users/:user_id/roles" do
    before { sign_in admin }

    it "grants basic access from none" do
      target = create(:user, :no_basic)

      patch update_user_roles_path(target), params: { role: "basic" }

      expect(response).to redirect_to(user_path(target))
      expect(target.reload).to be_basic_access
    end

    it "grants member access and basic access" do
      target = create(:user, :no_basic)

      patch update_user_roles_path(target), params: { role: "member" }

      target.reload
      expect(target.has_role?(:member)).to be(true)
      expect(target).to be_basic_access
    end

    it "downgrades member to basic" do
      target = create(:user)
      AccountRoles.grant!(target, :member)

      patch update_user_roles_path(target), params: { role: "basic" }

      target.reload
      expect(target.has_role?(:member)).to be(false)
      expect(target).to be_basic_access
    end

    it "grants super admin and ensures basic access without changing super_user" do
      target = create(:user, :no_basic)

      patch update_user_roles_path(target), params: { role: "super_admin" }

      target.reload
      expect(target.has_role?(:super_admin)).to be(true)
      expect(target).to be_basic_access
      expect(target).not_to be_super_user
    end

    it "downgrades super admin to basic" do
      target = create(:user, :no_basic)
      AccountRoles.grant!(target, :super_admin)

      patch update_user_roles_path(target), params: { role: "basic" }

      target.reload
      expect(target.has_role?(:super_admin)).to be(false)
      expect(target).to be_basic_access
    end

    it "rejects an unmanaged role" do
      target = create(:user)

      patch update_user_roles_path(target), params: { role: "manager" }

      expect(response).to have_http_status(:not_found)
    end

    it "updates the role-related sections with a turbo stream" do
      target = create(:user, :no_basic)

      patch update_user_roles_path(target), params: { role: "super_admin" }, headers: turbo_headers

      expect(response.media_type).to eq("text/vnd.turbo-stream.html")
      expect(response.body).to include('target="user_header_badges"', 'target="user_account_progress"', 'target="user_roles_panel"')
    end

    it "shows the role selector and revoke button for basic users" do
      target = create(:user)

      get user_path(target)

      expect(response.body).to include("Role access", "Revoke basic access")
      expect(response.body).to include(user_role_path(target, role: "basic"))
    end

    it "shows a disabled no-access placeholder for users without access" do
      target = create(:user, :no_basic)

      get user_path(target)

      option = Nokogiri::HTML(response.body).at_css('select#role option[value="none"]')
      expect(option["disabled"]).to be_present
      expect(option["selected"]).to be_present
    end

    it "shows only the sign-in block message for a locked user" do
      target = create(:user, :locked, :with_person)

      get user_path(target)

      expect(response.body).to include("Unlock or reactivate this account before sending a sign-in link.")
      expect(response.body).not_to include("Grants Basic access if needed")
    end

    it "shows a separate paid member indicator for paid members" do
      target = create(:user, :with_person)
      membership = create(:membership, person: target.person)
      create(:membership_invoice, :comped, membership: membership)

      get user_path(target)

      expect(response.body).to include("Paid member")
    end

    it "does not show a paid member indicator for non-paid users" do
      target = create(:user, :with_person)

      get user_path(target)

      expect(response.body).not_to include("Paid member")
    end
  end
end
