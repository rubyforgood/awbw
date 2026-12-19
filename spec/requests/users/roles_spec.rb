require "rails_helper"

RSpec.describe "User roles", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:turbo_headers) { { "Accept" => "text/vnd.turbo-stream.html" } }

  describe "POST /users/:user_id/roles" do
    context "as an admin" do
      before { sign_in admin }

      it "grants basic access" do
        target = create(:user, :no_basic)

        post user_roles_path(target, role: "basic")

        expect(response).to redirect_to(user_path(target))
        expect(target.reload).to be_basic_access
      end

      it "grants super admin and ensures basic access" do
        target = create(:user, :no_basic)

        post user_roles_path(target, role: "super_admin")

        target.reload
        expect(target).to be_super_user
        expect(target.has_role?(:super_admin)).to be(true)
        expect(target).to be_basic_access
      end

      it "rejects an unmanaged role" do
        target = create(:user)

        post user_roles_path(target, role: "manager")

        expect(response).to have_http_status(:not_found)
      end

      it "updates the role-related sections with a turbo stream" do
        target = create(:user, :no_basic)

        post user_roles_path(target, role: "basic"), headers: turbo_headers

        expect(response.media_type).to eq("text/vnd.turbo-stream.html")
        expect(response.body).to include('target="user_header_badges"', 'target="user_account_progress"', 'target="user_roles_panel"')
        expect(response.body).not_to include('target="user_identity_section"')
      end
    end

    context "as a regular user" do
      it "does not grant access" do
        sign_in create(:user)
        target = create(:user, :no_basic)

        post user_roles_path(target, role: "basic")

        expect(response).to redirect_to(root_path)
        expect(target.reload).not_to be_basic_access
      end
    end
  end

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
end
