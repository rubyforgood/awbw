require "rails_helper"

RSpec.describe RolePolicy, type: :policy do
  let(:admin_user) { build_stubbed :user, :admin }
  let(:regular_user) { build_stubbed :user }

  def policy_for(record: nil, user:)
    described_class.new(record, user: user)
  end

  describe "#manage?" do
    it "is allowed for an admin" do
      expect(policy_for(record: Role, user: admin_user)).to be_allowed_to(:manage?)
    end

    it "is denied for a regular user" do
      expect(policy_for(record: Role, user: regular_user)).not_to be_allowed_to(:manage?)
    end
  end

  describe "#create? and #destroy?" do
    it "follows manage?" do
      expect(policy_for(record: Role, user: admin_user)).to be_allowed_to(:create?)
      expect(policy_for(record: Role, user: admin_user)).to be_allowed_to(:destroy?)
      expect(policy_for(record: Role, user: regular_user)).not_to be_allowed_to(:create?)
      expect(policy_for(record: Role, user: regular_user)).not_to be_allowed_to(:destroy?)
    end
  end
end
