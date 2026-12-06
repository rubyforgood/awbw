require "rails_helper"

RSpec.describe GrantPeriodPolicy, type: :policy do
  let(:period) { build_stubbed :grant_period }

  def policy_for(user:)
    described_class.new(period, user: user)
  end

  %i[index? new? create? edit? update? destroy?].each do |rule|
    describe "##{rule}" do
      it { expect(policy_for(user: build_stubbed(:user, :admin))).to be_allowed_to(rule) }
      it { expect(policy_for(user: build_stubbed(:user))).not_to be_allowed_to(rule) }
    end
  end

  describe "relation_scope" do
    let!(:existing) { create(:grant_period) }

    it "returns every period for admins and none for others" do
      expect(policy_for(user: create(:user, :admin)).apply_scope(GrantPeriod.all, type: :active_record_relation)).to contain_exactly(existing)
      expect(policy_for(user: create(:user)).apply_scope(GrantPeriod.all, type: :active_record_relation)).to be_empty
    end
  end
end
