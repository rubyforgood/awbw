require "rails_helper"

RSpec.describe OrganizationPolicy, type: :policy do
  let(:admin_user) { build_stubbed(:user, :admin) }
  let(:regular_user) { build_stubbed(:user) }
  let(:facilitator_user) { persisted_basic_user(:facilitator) }

  let(:organization) { build_stubbed(:organization) }

  def policy_for(record: nil, user:)
    described_class.new(record, user: user)
  end

  def in_production
    allow(Rails.env).to receive(:production?).and_return(true)
  end

  describe "#snapshot?" do
    it "is for admins only" do
      expect(policy_for(record: organization, user: admin_user)).to be_allowed_to(:snapshot?)
      expect(policy_for(record: organization, user: facilitator_user)).not_to be_allowed_to(:snapshot?)
      expect(policy_for(record: organization, user: nil)).not_to be_allowed_to(:snapshot?)
    end
  end

  describe "#index?" do
    context "with admin user" do
      subject { policy_for(user: admin_user) }

      it { is_expected.to be_allowed_to(:index?) }

      it "stays allowed in production" do
        in_production
        is_expected.to be_allowed_to(:index?)
      end
    end

    context "with a signed-in user who isn't a facilitator" do
      subject { policy_for(user: regular_user) }

      it { is_expected.not_to be_allowed_to(:index?) }
    end

    context "with a facilitator" do
      subject { policy_for(user: facilitator_user) }

      it { is_expected.to be_allowed_to(:index?) }

      it "is denied in production" do
        in_production
        is_expected.not_to be_allowed_to(:index?)
      end
    end

    context "with no user" do
      subject { policy_for(user: nil) }

      it { is_expected.not_to be_allowed_to(:index?) }
    end
  end

  describe "#show?" do
    context "with admin user" do
      subject { policy_for(record: organization, user: admin_user) }

      it { is_expected.to be_allowed_to(:show?) }
    end

    context "with a signed-in user who isn't a facilitator" do
      subject { policy_for(record: organization, user: regular_user) }

      it "denies viewing a published organization" do
        allow(organization).to receive(:published?).and_return(true)
        is_expected.not_to be_allowed_to(:show?)
      end
    end

    context "with a facilitator" do
      subject { policy_for(record: organization, user: facilitator_user) }

      it "allows viewing a published organization" do
        allow(organization).to receive(:published?).and_return(true)
        is_expected.to be_allowed_to(:show?)
      end

      it "denies viewing an unpublished organization" do
        allow(organization).to receive(:published?).and_return(false)
        is_expected.not_to be_allowed_to(:show?)
      end

      it "is denied in production even for a published organization" do
        in_production
        allow(organization).to receive(:published?).and_return(true)
        is_expected.not_to be_allowed_to(:show?)
      end
    end

    context "with no user" do
      subject { policy_for(record: organization, user: nil) }

      it "stays denied for the public" do
        allow(organization).to receive(:published?).and_return(true)
        is_expected.not_to be_allowed_to(:show?)
      end
    end
  end

  describe "#show_attendance_breakdown?" do
    let(:organization) { create(:organization) }

    it "allows admins" do
      expect(policy_for(record: organization, user: admin_user)).to be_allowed_to(:show_attendance_breakdown?)
    end

    it "allows the organization's members" do
      member = create(:user, :with_person)
      create(:affiliation, organization: organization, person: member.person)
      expect(policy_for(record: organization, user: member)).to be_allowed_to(:show_attendance_breakdown?)
    end

    it "denies facilitators from other organizations" do
      expect(policy_for(record: organization, user: facilitator_user)).not_to be_allowed_to(:show_attendance_breakdown?)
    end
  end

  describe "#populations_served?" do
    context "with admin user" do
      subject { policy_for(record: organization, user: admin_user) }

      it { is_expected.to be_allowed_to(:populations_served?) }
    end

    context "with regular user in production" do
      subject { policy_for(record: organization, user: regular_user) }

      it { in_production; is_expected.not_to be_allowed_to(:populations_served?) }
    end
  end

  describe "relation_scope" do
    context "with admin user" do
      let(:policy) { policy_for(record: Organization, user: admin_user) }

      it "returns all organizations" do
        scope = policy.apply_scope(Organization.all, type: :active_record_relation)
        expect(scope).to eq(Organization.all)
      end
    end

    context "with a signed-in user who isn't a facilitator" do
      let(:policy) { policy_for(record: Organization, user: regular_user) }

      it "returns no organizations" do
        scope = policy.apply_scope(Organization.all, type: :active_record_relation)
        expect(scope.to_sql).to eq(Organization.none.to_sql)
      end
    end

    context "with a facilitator" do
      let(:policy) { policy_for(record: Organization, user: facilitator_user) }

      it "filters to published organizations" do
        scope = policy.apply_scope(Organization.all, type: :active_record_relation)
        expect(scope.to_sql).to eq(Organization.published.to_sql)
      end

      it "returns no organizations in production" do
        in_production
        scope = policy.apply_scope(Organization.all, type: :active_record_relation)
        expect(scope.to_sql).to eq(Organization.none.to_sql)
      end
    end

    context "with no user" do
      let(:policy) { policy_for(record: Organization, user: nil) }

      it "returns no organizations" do
        scope = policy.apply_scope(Organization.all, type: :active_record_relation)
        expect(scope.to_sql).to eq(Organization.none.to_sql)
      end
    end
  end

  describe "relation_scope(:currently_affiliated)" do
    def scope_for(user)
      policy_for(record: Organization, user: user)
        .apply_scope(Organization.all, type: :active_record_relation, name: :currently_affiliated)
    end

    it "returns all organizations for an admin" do
      expect(scope_for(admin_user)).to eq(Organization.all)
    end

    it "returns only organizations with an active affiliation for the user's person" do
      person = create(:person)
      user = create(:user, person: person)
      active_org = create(:organization)
      ended_org = create(:organization)
      flagged_org = create(:organization)
      upcoming_org = create(:organization)
      create(:organization)
      create(:affiliation, person: person, organization: active_org)
      create(:affiliation, person: person, organization: active_org, start_date: 5.years.ago, end_date: 3.years.ago)
      create(:affiliation, person: person, organization: ended_org, start_date: 3.years.ago, end_date: 2.years.ago)
      create(:affiliation, person: person, organization: flagged_org, inactive: true)
      create(:affiliation, person: person, organization: upcoming_org, start_date: 1.month.from_now)

      expect(scope_for(user)).to contain_exactly(active_org)
    end

    it "returns no organizations for a user without a person" do
      expect(scope_for(regular_user).to_sql).to eq(Organization.none.to_sql)
    end
  end
end
