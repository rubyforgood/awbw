require "rails_helper"

RSpec.describe WorkshopIdeaPolicy, type: :policy do
  let(:person) { build_stubbed(:person) }
  let(:credited_user) { build_stubbed(:user, person: person) }

  def policy_for(record:, user:)
    described_class.new(record, user: user)
  end

  def in_production
    allow(Rails.env).to receive(:production?).and_return(true)
  end

  %i[new? create?].each do |rule|
    describe "##{rule}" do
      let(:idea) { WorkshopIdea.new }

      it "allows an admin, including in production" do
        admin = build_stubbed(:user, :admin)
        expect(policy_for(record: idea, user: admin)).to be_allowed_to(rule)
        in_production
        expect(policy_for(record: idea, user: admin)).to be_allowed_to(rule)
      end

      it "allows a member outside production" do
        allow(credited_user).to receive(:has_role?).and_return(false)
        allow(credited_user).to receive(:has_role?).with(:member).and_return(true)
        expect(policy_for(record: idea, user: credited_user)).to be_allowed_to(rule)
      end

      it "denies a user without member access outside production" do
        allow(credited_user).to receive(:has_role?).and_return(false)
        allow(credited_user).to receive(:paid_member?).and_return(false)
        expect(policy_for(record: idea, user: credited_user)).not_to be_allowed_to(rule)
      end

      it "denies a member in production" do
        allow(credited_user).to receive(:has_role?).and_return(false)
        allow(credited_user).to receive(:has_role?).with(:member).and_return(true)
        in_production
        expect(policy_for(record: idea, user: credited_user)).not_to be_allowed_to(rule)
      end

      it "denies a guest" do
        expect(policy_for(record: idea, user: nil)).not_to be_allowed_to(rule)
      end
    end
  end

  describe "#show?" do
    it "allows an admin" do
      idea = build_stubbed(:workshop_idea, created_by: build_stubbed(:user))
      expect(policy_for(record: idea, user: build_stubbed(:user, :admin))).to be_allowed_to(:show?)
    end

    it "allows the submitter" do
      submitter = build_stubbed(:user)
      idea = build_stubbed(:workshop_idea, created_by: submitter)
      expect(policy_for(record: idea, user: submitter)).to be_allowed_to(:show?)
    end

    it "allows the credited author" do
      idea = build_stubbed(:workshop_idea, created_by: build_stubbed(:user), author: person)
      expect(policy_for(record: idea, user: credited_user)).to be_allowed_to(:show?)
    end

    it "denies anyone else" do
      idea = build_stubbed(:workshop_idea, created_by: build_stubbed(:user), author: build_stubbed(:person))
      expect(policy_for(record: idea, user: credited_user)).not_to be_allowed_to(:show?)
    end

    it "denies a guest" do
      idea = build_stubbed(:workshop_idea, created_by: build_stubbed(:user))
      expect(policy_for(record: idea, user: nil)).not_to be_allowed_to(:show?)
    end
  end
end
