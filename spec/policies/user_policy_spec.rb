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
