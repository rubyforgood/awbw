require "rails_helper"

RSpec.describe EventStaffPolicy, type: :policy do
  let(:event_staff) { build(:event_staff) }
  let(:admin_user) { create(:user, :admin) }
  let(:regular_user) { create(:user, super_user: false) }

  def policy_for(user:)
    described_class.new(event_staff, user: user)
  end

  %i[index? new? create? edit? update? destroy?].each do |rule|
    describe "##{rule}" do
      it { expect(policy_for(user: admin_user)).to be_allowed_to(rule) }
      it { expect(policy_for(user: regular_user)).not_to be_allowed_to(rule) }
      it { expect(policy_for(user: nil)).not_to be_allowed_to(rule) }
    end
  end
end
