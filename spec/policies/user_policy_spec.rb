require "rails_helper"

RSpec.describe UserPolicy, type: :policy do
  let(:user) { build_stubbed(:user) }

  def policy_for(record:, user:)
    described_class.new(record, user: user)
  end

  describe "#own_account?" do
    it "allows the user viewing their own account" do
      expect(policy_for(record: user, user: user)).to be_allowed_to(:own_account?)
    end

    it "denies an admin viewing someone else's account" do
      expect(policy_for(record: user, user: build_stubbed(:user, :admin))).not_to be_allowed_to(:own_account?)
    end

    it "denies a guest" do
      expect(policy_for(record: user, user: nil)).not_to be_allowed_to(:own_account?)
    end
  end

  describe "#send_sign_in_instructions?" do
    it "allows an admin" do
      expect(policy_for(record: build_stubbed(:user), user: build_stubbed(:user, :admin)))
        .to be_allowed_to(:send_sign_in_instructions?)
    end

    it "denies a regular user" do
      expect(policy_for(record: build_stubbed(:user), user: build_stubbed(:user)))
        .not_to be_allowed_to(:send_sign_in_instructions?)
    end
  end

  describe "#revoke_access?" do
    let(:admin) { create(:user, :admin) }

    it "allows an admin to revoke basic access" do
      target = create(:user)
      AccountRoles.grant!(target, :basic)

      expect(policy_for(record: target, user: admin)).to be_allowed_to(:revoke_access?)
    end

    it "allows an admin to revoke an account without basic access" do
      expect(policy_for(record: create(:user), user: admin)).to be_allowed_to(:revoke_access?)
    end

    it "allows an admin to revoke a super user" do
      target = create(:user, :admin)
      AccountRoles.grant!(target, :basic)

      expect(policy_for(record: target, user: admin)).to be_allowed_to(:revoke_access?)
    end

    it "allows an admin to revoke an account with a higher role" do
      target = create(:user)
      AccountRoles.grant!(target, :member)

      expect(policy_for(record: target, user: admin)).to be_allowed_to(:revoke_access?)
    end

    it "denies a regular user" do
      target = create(:user)
      AccountRoles.grant!(target, :basic)

      expect(policy_for(record: target, user: create(:user))).not_to be_allowed_to(:revoke_access?)
    end
  end

  describe "#change_password? / #update_password?" do
    it "allows an account with basic access" do
      user = create(:user)
      AccountRoles.grant!(user, :basic)

      expect(policy_for(record: user, user: user)).to be_allowed_to(:change_password?)
      expect(policy_for(record: user, user: user)).to be_allowed_to(:update_password?)
    end

    it "denies an account without basic access" do
      user = create(:user, :no_basic)

      expect(policy_for(record: user, user: user)).not_to be_allowed_to(:change_password?)
      expect(policy_for(record: user, user: user)).not_to be_allowed_to(:update_password?)
    end
  end
end
