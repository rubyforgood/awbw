require "rails_helper"

RSpec.describe "users/show", type: :view do
  let(:user) do
    create(
      :user,
      email: "email@example.com",
      super_user: false,
      sign_in_count: 3,
      current_sign_in_at: 1.day.ago,
      last_sign_in_at: 2.days.ago
    )
  end

  before do
    assign(:user, user.decorate)
    assign(:account_events, Ahoy::Event.none.paginate(page: 1))
    assign(:comments, user.comments.none.paginate(page: 1))
  end

  # --------------------------------------------------
  # ADMIN VIEW
  # --------------------------------------------------
  context "when current user is an admin" do
    let(:admin) { create(:user, :admin) }

    before do
      allow(view).to receive(:current_user).and_return(admin)
      allow(view).to receive(:allowed_to?).and_return(true)
      render
    end

    it "shows navigation buttons" do
      expect(rendered).to have_link("Users", href: users_path)
      expect(rendered).to have_link("Edit", href: edit_user_path(user))
    end

    it "renders identity info" do
      expect(rendered).to include("email@example.com")
    end

    it "renders the account progress timeline in place of an account status section" do
      expect(rendered).to include("Account progress")
      expect(rendered).not_to include("Account status")
    end

    it "puts the last login and login count in the progress heading" do
      expect(rendered).to include("Last login #{user.current_sign_in_at.strftime("%b %-d, %Y")}", "3 logins")
      expect(rendered).not_to include("Current login", "Sign-in count")
    end
  end

  # --------------------------------------------------
  # INVITE BUTTON
  # --------------------------------------------------
  context "when user is unconfirmed" do
    let(:admin) { create(:user, :admin) }
    let(:unconfirmed_user) do
      create(:user, :unconfirmed, :no_basic, email: "unconfirmed@example.com")
    end

    before do
      assign(:user, unconfirmed_user.decorate)
      assign(:account_events, Ahoy::Event.none.paginate(page: 1))
      assign(:comments, unconfirmed_user.comments.none.paginate(page: 1))
      allow(view).to receive(:current_user).and_return(admin)
      allow(view).to receive(:allowed_to?).and_return(true)
      render
    end

    it "shows invite button" do
      expect(rendered).to have_button("Send email invite")
    end
  end

  context "when user has portal access" do
    let(:admin) { create(:user, :admin) }

    before do
      AccountRoles.grant!(user, :basic)
      assign(:user, user.decorate)
      allow(view).to receive(:current_user).and_return(admin)
      allow(view).to receive(:allowed_to?).and_return(true)
      render
    end

    it "does not show invite button" do
      expect(rendered).not_to have_button("Send email invite")
    end
  end

  context "when user is confirmed without access" do
    let(:admin) { create(:user, :admin) }
    let(:user) { create(:user, :no_basic) }

    before do
      assign(:user, user.decorate)
      allow(view).to receive(:current_user).and_return(admin)
      allow(view).to receive(:allowed_to?).and_return(true)
      render
    end

    it "shows the invite button" do
      expect(rendered).to have_button("Send email invite")
    end
  end

  # --------------------------------------------------
  # NON-ADMIN VIEW
  # --------------------------------------------------
  context "when current user is not an admin" do
    let(:regular_user) { create(:user) }

    before do
      allow(view).to receive(:current_user).and_return(regular_user)
      render
    end

    it "redirects to root" do
      # redirect to root is handled by request spec, so we just test that the view doesn't render admin-only content
      expect(rendered).not_to have_link("Users")
      expect(rendered).not_to have_link("Edit")
    end
  end

  # --------------------------------------------------
  # FACILITATOR ASSOCIATION
  # --------------------------------------------------
  context "when user has no person" do
    let(:admin) { create(:user, :admin) }

    before do
      allow(view).to receive(:current_user).and_return(admin)
      allow(view).to receive(:allowed_to?).and_return(true)
      render
    end

    it "shows person creation prompt" do
      expect(rendered).to include("Not associated with a person")
      expect(rendered).to have_link("Create person")
    end
  end
end
