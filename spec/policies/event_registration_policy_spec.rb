require "rails_helper"

RSpec.describe EventRegistrationPolicy, type: :policy do
  let(:admin_user) { build_stubbed :user, :admin }

  def policy_for(registration, user: nil)
    described_class.new(registration, user: user)
  end

  describe "#edit_completed_on?" do
    let(:registration) { build_stubbed(:event_registration, status: "attended") }

    it "is allowed for an admin" do
      expect(policy_for(registration, user: admin_user)).to be_allowed_to(:edit_completed_on?)
    end

    it "is denied for the registrant and for a visitor" do
      registrant_user = build_stubbed(:user, person: registration.registrant)
      expect(policy_for(registration, user: registrant_user)).not_to be_allowed_to(:edit_completed_on?)
      expect(policy_for(registration)).not_to be_allowed_to(:edit_completed_on?)
    end
  end

  describe "#access_callouts?" do
    it "is allowed for a registration that isn't cancelled" do
      %w[ registered attended incomplete_attendance no_show transferred_out ].each do |status|
        expect(policy_for(build_stubbed(:event_registration, status:))).to be_allowed_to(:access_callouts?)
      end
    end

    it "is denied for a cancelled registration, even to an admin" do
      registration = build_stubbed(:event_registration, status: "cancelled")
      expect(policy_for(registration)).not_to be_allowed_to(:access_callouts?)
      expect(policy_for(registration, user: admin_user)).not_to be_allowed_to(:access_callouts?)
    end
  end
end
