require "rails_helper"

RSpec.describe StaffAliasPolicy, type: :policy do
  def policy_for(user)
    described_class.new(StaffAlias, user: user)
  end

  it { expect(policy_for(create(:user, :admin))).to be_allowed_to(:index?) }
  it { expect(policy_for(create(:user))).not_to be_allowed_to(:index?) }
  it { expect(policy_for(nil)).not_to be_allowed_to(:index?) }
end
