require "rails_helper"

RSpec.describe EventPolicy, type: :policy do
  let(:admin_user) { build_stubbed :user, :admin }
  let(:regular_user) { build_stubbed :user }
  let(:published_event) { build_stubbed :event, :published }
  let(:public_event) { build_stubbed :event, publicly_visible: true  }
  let(:unpublished_event) { build_stubbed :event, :unpublished }
  let(:owned_unpublished_event) { build_stubbed :event, :unpublished, created_by: regular_user }
  let(:owned_ended_event) { build_stubbed :event, :published, :ended, created_by: regular_user }
  let(:ended_event) { build_stubbed :event, :published, :ended }
  let(:open_registration_event) { build_stubbed :event, registration_close_date: 1.day.from_now }
  let(:closed_registration_event) { build_stubbed :event, registration_close_date: 1.day.ago }

  def policy_for(record: nil, user:)
    described_class.new(record, user: user)
  end

  describe "#index?" do
    context "with admin user" do
      subject { policy_for(user: admin_user) }

      it { is_expected.to be_allowed_to(:index?) }
    end

    context "with regular user" do
      subject { policy_for(user: regular_user) }

      it { is_expected.to be_allowed_to(:index?) }
    end

    context "with no user" do
      subject { policy_for(user: nil) }

      it { is_expected.to be_allowed_to(:index?) }
    end
  end

  describe "#search?" do
    context "with admin user" do
      subject { policy_for(user: admin_user) }

      it { is_expected.to be_allowed_to(:search?) }
    end

    context "with regular user" do
      subject { policy_for(user: regular_user) }

      it { is_expected.not_to be_allowed_to(:search?) }
    end

    context "with no user" do
      subject { policy_for(user: nil) }

      it { is_expected.not_to be_allowed_to(:search?) }
    end
  end

  describe "#show?" do
    context "when event is visible" do
      context "with admin user" do
        subject { policy_for(record: published_event, user: admin_user) }

        it { is_expected.to be_allowed_to(:show?) }
      end

      context "with regular user" do
        subject { policy_for(record: published_event, user: regular_user) }

        it { is_expected.to be_allowed_to(:show?) }
      end

      context "with no user" do
        subject { policy_for(record: public_event, user: nil) }

        it { is_expected.to be_allowed_to(:show?) }
      end
    end

    context "when event has ended" do
      context "with admin user" do
        subject { policy_for(record: ended_event, user: admin_user) }

        it { is_expected.to be_allowed_to(:show?) }
      end

      context "with registered user" do
        subject { policy_for(record: ended_event, user: regular_user) }

        before { allow(ended_event).to receive(:actively_registered?).with(regular_user.person).and_return(true) }

        it { is_expected.to be_allowed_to(:show?) }
      end

      context "with unregistered user" do
        subject { policy_for(record: ended_event, user: regular_user) }

        it { is_expected.to be_allowed_to(:show?) }
      end

      context "with a facilitator who didn't register" do
        let(:facilitator) { create(:user, :facilitator) }

        it "allows a published event" do
          expect(policy_for(record: create(:event, :published, :ended), user: facilitator)).to be_allowed_to(:show?)
        end

        it "denies an unpublished one" do
          expect(policy_for(record: create(:event, :ended, published: false), user: facilitator)).not_to be_allowed_to(:show?)
        end
      end

      context "with no user" do
        subject { policy_for(record: ended_event, user: nil) }

        it { is_expected.not_to be_allowed_to(:show?) }
      end

      context "with no user on a publicly visible event" do
        subject { policy_for(record: build_stubbed(:event, :published, :ended, :publicly_visible), user: nil) }

        it { is_expected.to be_allowed_to(:show?) }
      end

      context "with regular user on an unpublished event" do
        subject { policy_for(record: build_stubbed(:event, :unpublished, :ended), user: regular_user) }

        it { is_expected.not_to be_allowed_to(:show?) }
      end
    end

    context "when event is not visible" do
      context "with admin user" do
        subject { policy_for(record: unpublished_event, user: admin_user) }

        it { is_expected.to be_allowed_to(:show?) }
      end

      context "with regular user" do
        subject { policy_for(record: unpublished_event, user: regular_user) }

        it { is_expected.not_to be_allowed_to(:show?) }
      end

      context "with no user" do
        subject { policy_for(record: unpublished_event, user: nil) }

        it { is_expected.not_to be_allowed_to(:show?) }
      end

      context "with the event's owner" do
        subject { policy_for(record: owned_unpublished_event, user: regular_user) }

        it { is_expected.to be_allowed_to(:show?) }
      end
    end

    context "when the owner's event has ended" do
      subject { policy_for(record: owned_ended_event, user: regular_user) }

      it { is_expected.to be_allowed_to(:show?) }
    end
  end

  describe "#manage?" do
    context "with admin user" do
      subject { policy_for(user: admin_user) }

      it { is_expected.to be_allowed_to(:manage?) }
    end

    context "with regular user" do
      subject { policy_for(user: regular_user) }

      it { is_expected.not_to be_allowed_to(:manage?) }
    end

    context "with no user" do
      subject { policy_for(user: nil) }

      it { is_expected.not_to be_allowed_to(:manage?) }
    end
  end

  describe "#copy?" do
    it "allows admins only, not the event's owner" do
      owned_event = build_stubbed :event, created_by: regular_user

      expect(policy_for(record: owned_event, user: admin_user)).to be_allowed_to(:copy?)
      expect(policy_for(record: owned_event, user: regular_user)).not_to be_allowed_to(:copy?)
    end
  end

  describe "#dashboard?" do
    let(:owned_event) { build_stubbed :event, created_by: regular_user }

    context "with admin user" do
      subject { policy_for(record: published_event, user: admin_user) }

      it { is_expected.to be_allowed_to(:dashboard?) }
    end

    context "with owner" do
      subject { policy_for(record: owned_event, user: regular_user) }

      it { is_expected.to be_allowed_to(:dashboard?) }
    end

    context "with non-owner regular user" do
      subject { policy_for(record: published_event, user: regular_user) }

      it { is_expected.not_to be_allowed_to(:dashboard?) }
    end

    context "with no user" do
      subject { policy_for(record: published_event, user: nil) }

      it { is_expected.not_to be_allowed_to(:dashboard?) }
    end
  end

  describe "#attendance?" do
    let(:owned_event) { build_stubbed :event, created_by: regular_user }

    context "with admin user" do
      subject { policy_for(record: published_event, user: admin_user) }

      it { is_expected.to be_allowed_to(:attendance?) }
    end

    context "with owner" do
      subject { policy_for(record: owned_event, user: regular_user) }

      it { is_expected.to be_allowed_to(:attendance?) }
    end

    context "with non-owner regular user" do
      subject { policy_for(record: published_event, user: regular_user) }

      it { is_expected.not_to be_allowed_to(:attendance?) }
    end

    context "with no user" do
      subject { policy_for(record: published_event, user: nil) }

      it { is_expected.not_to be_allowed_to(:attendance?) }
    end
  end

  describe "#form_submissions?" do
    let(:owned_event) { build_stubbed :event, created_by: regular_user }

    context "with admin user" do
      subject { policy_for(record: published_event, user: admin_user) }

      it { is_expected.to be_allowed_to(:form_submissions?) }
    end

    context "with owner" do
      subject { policy_for(record: owned_event, user: regular_user) }

      it { is_expected.to be_allowed_to(:form_submissions?) }
    end

    context "with non-owner regular user" do
      subject { policy_for(record: published_event, user: regular_user) }

      it { is_expected.not_to be_allowed_to(:form_submissions?) }
    end

    context "with no user" do
      subject { policy_for(record: published_event, user: nil) }

      it { is_expected.not_to be_allowed_to(:form_submissions?) }
    end
  end

  describe "#person_form_submission?" do
    let(:owned_event) { build_stubbed :event, created_by: regular_user }
    let(:person) { build_stubbed :person }

    def policy_for_person(record:, user:, person: nil)
      described_class.new(record, user: user, person: person)
    end

    context "with admin user" do
      subject { policy_for_person(record: published_event, user: admin_user, person: person) }

      it { is_expected.to be_allowed_to(:person_form_submission?) }
    end

    context "with owner" do
      subject { policy_for_person(record: owned_event, user: regular_user, person: person) }

      it { is_expected.to be_allowed_to(:person_form_submission?) }
    end

    context "when the viewer is that person" do
      let(:viewer) { build_stubbed :user, person: person }

      subject { policy_for_person(record: published_event, user: viewer, person: person) }

      it { is_expected.to be_allowed_to(:person_form_submission?) }
    end

    context "with a non-owner regular user viewing someone else" do
      subject { policy_for_person(record: published_event, user: regular_user, person: person) }

      it { is_expected.not_to be_allowed_to(:person_form_submission?) }
    end

    context "with no user" do
      subject { policy_for_person(record: published_event, user: nil, person: person) }

      it { is_expected.not_to be_allowed_to(:person_form_submission?) }
    end
  end

  describe "#registrants?" do
    let(:owned_event) { build_stubbed :event, created_by: regular_user }

    context "with admin user" do
      subject { policy_for(record: published_event, user: admin_user) }

      it { is_expected.to be_allowed_to(:registrants?) }
    end

    context "with owner" do
      subject { policy_for(record: owned_event, user: regular_user) }

      it { is_expected.to be_allowed_to(:registrants?) }
    end

    context "with non-owner regular user" do
      subject { policy_for(record: published_event, user: regular_user) }

      it { is_expected.not_to be_allowed_to(:registrants?) }
    end

    context "with no user" do
      subject { policy_for(record: published_event, user: nil) }

      it { is_expected.not_to be_allowed_to(:registrants?) }
    end
  end

  describe "aliases to :manage?" do
    let(:policy) { policy_for(user: admin_user) }

    describe "#new?" do
      it "is an alias of :manage? authorization rule" do
        expect(:new?).to be_an_alias_of(policy, :manage?)
      end
    end

    describe "#create?" do
      it "is an alias of :manage? authorization rule" do
        expect(:create?).to be_an_alias_of(policy, :manage?)
      end
    end
  end

  describe "#edit?" do
    let(:owned_event) { build_stubbed :event, created_by: regular_user }

    context "with admin user" do
      subject { policy_for(record: published_event, user: admin_user) }

      it { is_expected.to be_allowed_to(:edit?) }
    end

    context "with owner" do
      subject { policy_for(record: owned_event, user: regular_user) }

      it { is_expected.to be_allowed_to(:edit?) }
    end

    context "with non-owner regular user" do
      subject { policy_for(record: published_event, user: regular_user) }

      it { is_expected.not_to be_allowed_to(:edit?) }
    end
  end

  describe "#google_analytics?" do
    context "with admin user" do
      subject { policy_for(record: published_event, user: admin_user) }

      it { is_expected.to be_allowed_to(:google_analytics?) }
    end

    context "with regular user" do
      subject { policy_for(record: published_event, user: regular_user) }

      it { is_expected.not_to be_allowed_to(:google_analytics?) }
    end

    context "with no user" do
      subject { policy_for(record: published_event, user: nil) }

      it { is_expected.not_to be_allowed_to(:google_analytics?) }
    end
  end

  describe "#preview?" do
    it "is an alias of :edit? authorization rule" do
      policy = policy_for(record: published_event, user: admin_user)
      expect(:preview?).to be_an_alias_of(policy, :edit?)
    end
  end

  describe "#update?" do
    let(:owned_event) { build_stubbed :event, created_by: regular_user }

    context "with admin user" do
      subject { policy_for(record: published_event, user: admin_user) }

      it { is_expected.to be_allowed_to(:update?) }
    end

    context "with owner" do
      subject { policy_for(record: owned_event, user: regular_user) }

      it { is_expected.to be_allowed_to(:update?) }
    end

    context "with non-owner regular user" do
      subject { policy_for(record: published_event, user: regular_user) }

      it { is_expected.not_to be_allowed_to(:update?) }
    end
  end

  describe "relation_scope" do
    context "with admin user" do
      let(:policy) { policy_for(record: Event, user: admin_user) }

      it "returns all events" do
        scope = policy.apply_scope(Event.all, type: :active_record_relation)
        expect(scope).to eq(Event.all)
      end
    end

    context "with regular user" do
      let(:policy) { policy_for(record: Event, user: regular_user) }

      it "returns only visible events with open registration, recently ended, or active registrations" do
        scope = policy.apply_scope(Event.all, type: :active_record_relation)
        sql = scope.to_sql
        expect(sql).to include('`events`.`published` = TRUE')
        expect(sql).to include("events.end_date BETWEEN")
        expect(sql).to include("events.end_date >=")
        expect(sql).to include("events.registration_close_date IS NULL OR events.registration_close_date >=")
        expect(sql).to include("LEFT OUTER JOIN event_registrations")
        expect(sql).to include("event_registrations.status IN")
      end
    end

    context "with no user" do
      let(:policy) { policy_for(record: Event, user: nil) }

      it "excludes long-ended events and events with closed registration" do
        scope = policy.apply_scope(Event.all, type: :active_record_relation)
        sql = scope.to_sql
        expect(sql).to include('`events`.`published` = TRUE')
        expect(sql).to include("events.end_date BETWEEN")
        expect(sql).to include("events.end_date >=")
        expect(sql).to include("events.registration_close_date IS NULL OR events.registration_close_date >=")
        expect(sql).not_to include("LEFT OUTER JOIN")
      end
    end
  end

  # The report suite's rows: what the viewer may aggregate over, regardless of the
  # filter params they send.
  describe "relation_scope(:reportable)" do
    let!(:owner) { create(:user) }
    let!(:owned) { create(:event, created_by: owner) }
    let!(:other) { create(:event) }

    def reportable_for(user)
      described_class.new(Event, user: user)
        .apply_scope(Event.all, type: :active_record_relation, name: :reportable)
    end

    it "returns every event for an admin" do
      expect(reportable_for(create(:user, :admin))).to contain_exactly(owned, other)
    end

    it "returns only their own events for an event owner" do
      expect(reportable_for(owner)).to contain_exactly(owned)
    end

    it "returns nothing for a user who owns no events" do
      expect(reportable_for(create(:user))).to be_empty
    end

    it "returns nothing for a guest" do
      expect(reportable_for(nil)).to be_empty
    end
  end

  describe "#cross_event_reports?" do
    let!(:owner) { create(:user) }

    before { create(:event, created_by: owner) }

    it "allows an admin" do
      expect(policy_for(record: Event, user: create(:user, :admin))).to be_allowed_to(:cross_event_reports?)
    end

    it "allows an event owner — the :reportable scope narrows their rows" do
      expect(policy_for(record: Event, user: owner)).to be_allowed_to(:cross_event_reports?)
    end

    it "denies a user who owns no events" do
      expect(policy_for(record: Event, user: create(:user))).not_to be_allowed_to(:cross_event_reports?)
    end

    it "denies a guest" do
      expect(policy_for(record: Event, user: nil)).not_to be_allowed_to(:cross_event_reports?)
    end
  end
end
