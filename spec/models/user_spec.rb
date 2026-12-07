require "rails_helper"

RSpec.describe User do
  # Use FactoryBot
  # let(:user) { build(:user) } # Keep build for simple validation tests

  describe "associations" do
    # Need create for association tests to work correctly with callbacks
    subject { create(:user) }

    it { should belong_to(:person).optional }
    it { should belong_to(:favorite_event).class_name("Event").optional }
    it { should have_many(:workshops) }
    it { should have_many(:workshop_logs) }
    it { should have_many(:reports) }
    # Through associations require more setup, test manually if complex
    # it { should have_many(:communal_reports).through(:organizations).source(:reports) }
    it { should have_many(:bookmarks).dependent(:destroy) }
    it { should have_many(:roles).dependent(:destroy) }
    it { should have_many(:bookmarked_workshops).through(:bookmarks).source(:bookmarkable) }
    it { should have_many(:bookmarked_resources).through(:bookmarks).source(:bookmarkable) }
    it { should have_many(:bookmarked_events).through(:bookmarks).source(:bookmarkable) }

    it { should have_many(:windows_types).through(:organizations) }
    it { should have_many(:resources) }
    it { should have_many(:user_forms).dependent(:destroy) }
    it { should have_many(:user_form_form_fields).through(:user_forms).dependent(:destroy) }
    # Custom scope/select for colleagues might interfere
    # it { should have_many(:colleagues).through(:organizations).source(:organization_users) }
    it { should have_many(:notifications).dependent(:nullify) } # As :noticeable

    # Nested Attributes
    it { should accept_nested_attributes_for(:user_forms) }
  end

  describe "strip_whitespace" do
    it "strips leading and trailing whitespace from email" do
      user = create(:user, email: "  jane@test.org  ")
      expect(user.email).to eq("jane@test.org")
    end
  end

  describe "validations" do
    # Devise validations (presence tested manually below, uniqueness tested with subject)
    subject { create(:user) } # Use create for uniqueness tests
    it { should validate_uniqueness_of(:email).case_insensitive }
    # it { should validate_length_of(:password).is_at_least(Devise.password_length.first).is_at_most(Devise.password_length.last) }

    # Manual presence tests (using build is fine here)
    let(:user) { build(:user) }
    it "is valid with valid attributes" do
      expect(user).to be_valid
    end

    it "is invalid without an email" do
      user.email = nil
      expect(user).not_to be_valid
      expect(user.errors[:email]).to include("can't be blank")
    end

    it "is invalid without a password" do
      user.password = nil
      expect(user).not_to be_valid
      expect(user.errors[:password]).to include("can't be blank")
    end

    # Commented out validations in model
    # it { should validate_presence_of(:first_name) }
    # it { should validate_presence_of(:last_name) }
  end

  describe "bookmark_associations" do
    it { should have_many(:bookmarks) }

    it "has many bookmarked_workshops through bookmarks" do
      expect(User.reflect_on_association(:bookmarked_workshops).macro).to eq(:has_many)
      expect(User.reflect_on_association(:bookmarked_workshops).options[:through]).to eq(:bookmarks)
      expect(User.reflect_on_association(:bookmarked_workshops).options[:source]).to eq(:bookmarkable)
    end

    it "has many bookmarked_resources through bookmarks" do
      expect(User.reflect_on_association(:bookmarked_resources).macro).to eq(:has_many)
      expect(User.reflect_on_association(:bookmarked_resources).options[:through]).to eq(:bookmarks)
      expect(User.reflect_on_association(:bookmarked_resources).options[:source]).to eq(:bookmarkable)
    end
  end

  describe "polymorphic source_type filtering" do
    let(:user) { create(:user) }
    let(:workshop) { create(:workshop) }
    let(:resource) { create(:resource) }

    before do
      user.bookmarks.create(bookmarkable: workshop)
      user.bookmarks.create(bookmarkable: resource)
    end

    it "bookmarked_workshops only includes Workshop bookmarks" do
      expect(user.bookmarked_workshops).to include(workshop)
      expect(user.bookmarked_workshops).not_to include(resource)
    end

    it "bookmarked_resources only includes Resource bookmarks" do
      expect(user.bookmarked_resources).to include(resource)
      expect(user.bookmarked_resources).not_to include(workshop)
    end
  end

  describe "#full_name" do
    context "when user has a person" do
      it "returns the person's full name" do
        person = create(:person, first_name: "John", last_name: "Doe")
        expect(person.user.full_name).to eq("John Doe")
      end
    end

    context "when user has no person" do
      it "returns the email" do
        user = build(:user)
        expect(user.full_name).to eq(user.email)
      end
    end
  end

  describe "#has_role?" do
    let(:user) { create(:user) }
    let(:organization) { create(:organization) }

    it "matches a global role" do
      create(:role, user: user, role: "member")

      expect(user.has_role?(:member)).to be(true)
    end

    it "matches a resource role on that resource" do
      create(:role, user: user, role: "manager", roleable: organization)

      expect(user.has_role?(:manager, on: organization)).to be(true)
    end

    it "does not match a resource role on another resource" do
      create(:role, user: user, role: "manager", roleable: organization)

      expect(user.has_role?(:manager, on: create(:organization))).to be(false)
    end

    it "does not match a global role when a resource is given" do
      create(:role, user: user, role: "member")

      expect(user.has_role?(:member, on: organization)).to be(false)
    end
  end

  describe "#basic_access?" do
    let(:user) { create(:user, :no_basic) }

    it "is true with an active basic role" do
      AccountRoles.grant!(user, :basic)

      expect(user.basic_access?).to be(true)
    end

    it "is false without a basic role" do
      expect(user.basic_access?).to be(false)
    end

    it "is false once the basic role has ended" do
      AccountRoles.grant!(user, :basic)
      AccountRoles.end!(user, :basic, reason: "revoked")

      expect(user.basic_access?).to be(false)
    end

    it "is false for a super user until the invite grants basic" do
      expect(create(:user, :admin, :no_basic).basic_access?).to be(false)
    end
  end

  describe ".invited" do
    it "includes active basic holders and excludes ended or ungranted accounts" do
      granted = create(:user, :no_basic)
      AccountRoles.grant!(granted, :basic)

      revoked = create(:user, :no_basic)
      AccountRoles.grant!(revoked, :basic)
      AccountRoles.end!(revoked, :basic, reason: "revoked")

      create(:user, :no_basic)

      expect(User.invited).to contain_exactly(granted)
    end
  end

  describe "#can_receive_sign_in_link?" do
    it "requires basic access" do
      user = create(:user, :no_basic)

      expect(user.can_receive_sign_in_link?).to be(false)

      AccountRoles.grant!(user, :basic)

      expect(user.reload.can_receive_sign_in_link?).to be(true)
    end

    it "is false when inactive" do
      user = create(:user, inactive: true)
      AccountRoles.grant!(user, :basic)

      expect(user.can_receive_sign_in_link?).to be(false)
    end

    it "is false when locked" do
      user = create(:user, locked: true)
      AccountRoles.grant!(user, :basic)

      expect(user.can_receive_sign_in_link?).to be(false)
    end
  end

  describe '#bookmark_for' do
    let(:user) { create(:user) }
    let(:workshop) { create(:workshop) }

    it 'returns the bookmark object if it exists' do
      bookmark = create(:bookmark, user: user, bookmarkable: workshop)
      expect(user.bookmark_for(workshop)).to eq(bookmark)
    end

    it 'returns nil if bookmark does not exist' do
      expect(user.bookmark_for(workshop)).to be_nil
    end
  end

  describe "person association" do
    it "can be created without a person" do
      user = create(:user)
      expect(user.person).to be_nil
    end

    it "can be linked to a person" do
      person = create(:person)
      expect(person.user).to eq(person.user)
      expect(person.user.person).to eq(person)
    end

    it "delegates organizations through person" do
      person = create(:person, :with_organization)
      expect(person.user.organizations).to eq(person.organizations)
    end
  end

  describe "syncing the login email to the person" do
    let(:person) { create(:person, user: nil, email: "work@example.com") }

    it "syncs when a new user is created for an existing person" do
      create(:user, email: "login@example.com", person: person)

      expect(person.reload).to have_attributes(email: "login@example.com", email_2: "work@example.com")
    end

    it "syncs when an existing user is linked to the person" do
      user = create(:user, email: "login@example.com")

      user.update!(person: person)

      expect(person.reload).to have_attributes(email: "login@example.com", email_2: "work@example.com")
    end

    it "syncs when a linked user's email changes" do
      user = create(:user, email: "login@example.com", person: person)
      user.skip_reconfirmation!

      user.update!(email: "new-login@example.com")

      expect(person.reload.email).to eq("new-login@example.com")
    end

    it "drops the old login address when the secondary email is taken" do
      user = create(:user, email: "first-login@example.com", person: person)
      user.update!(email: "renamed@example.com")

      user.confirm

      expect(person.reload).to have_attributes(email: "renamed@example.com", email_2: "work@example.com")
      expect(person.comments).to be_empty
    end
  end

  describe "#person_id_must_be_present_if_previously_set" do
    it "prevents removing person_id once set" do
      person = create(:person)
      user = person.user
      user.person_id = nil
      expect(user).not_to be_valid
      expect(user.errors[:person_id]).to include("cannot be removed once set")
    end

    it "allows saving when person_id remains set" do
      person = create(:person)
      user = person.user
      user.email = "updated@test.org"
      expect(user).to be_valid
    end

    it "allows user without person_id to remain without one" do
      user = create(:user)
      user.email = "updated@test.org"
      expect(user).to be_valid
    end
  end

  describe "validates_associated :person" do
    it "is invalid when associated person is invalid" do
      person = create(:person)
      user = person.user
      person.first_name = nil # Person requires first_name
      expect(user).not_to be_valid
    end
  end

  describe "#name" do
    it "returns person full_name when person is present" do
      person = build(:person, first_name: "Bob", last_name: "Smith")
      user = build(:user, person: person)
      expect(user.name).to eq("Bob Smith")
    end

    it "returns email when no person" do
      user = build(:user, person: nil)
      expect(user.name).to eq(user.email)
    end
  end

  describe "#active_for_authentication?" do
    it "returns true when not inactive" do
      user = create(:user, inactive: false)
      expect(user.active_for_authentication?).to be true
    end

    it "returns false when inactive" do
      user = create(:user, inactive: true)
      expect(user.active_for_authentication?).to be false
    end

    it "returns false when locked" do
      user = create(:user, locked: true)
      expect(user.active_for_authentication?).to be false
    end
  end

  describe "#valid_password?" do
    let(:password) { "MyString" }
    let(:user) { create(:user, password: password) }

    it "accepts the right password without basic access" do
      expect(user.valid_password?(password)).to be(true)
    end

    it "accepts the right password for an account with basic access" do
      AccountRoles.grant!(user, :basic)

      expect(user.valid_password?(password)).to be(true)
    end

    it "rejects the wrong password even with basic access" do
      AccountRoles.grant!(user, :basic)

      expect(user.valid_password?("wrong")).to be(false)
    end
  end

  describe "#valid_for_authentication?" do
    let(:password) { "MyString" }
    let(:user) { create(:user, :no_basic, password: password) }

    it "accepts an account with basic access" do
      AccountRoles.grant!(user, :basic)

      expect(user.valid_for_authentication? { user.valid_password?(password) }).to be(true)
    end

    it "rejects an account without basic access" do
      expect(user.valid_for_authentication? { user.valid_password?(password) }).to be(false)
    end

    it "rejects a wrong password with basic access" do
      AccountRoles.grant!(user, :basic)

      expect(user.valid_for_authentication? { user.valid_password?("wrong") }).to be(false)
    end
  end

  describe "#first_name_or_email" do
    it "returns person first_name when person exists" do
      person = create(:person, first_name: "Jane")
      expect(person.user.first_name_or_email).to eq("Jane")
    end

    it "returns email when no person" do
      user = create(:user)
      expect(user.first_name_or_email).to eq(user.email)
    end
  end

  describe "#deletable?" do
    it "returns true when user has no created records" do
      user = create(:user)
      expect(user.deletable?).to be true
    end

    it "returns false when user has created reports" do
      report = create(:report, workshop: create(:workshop))
      expect(report.created_by.deletable?).to be false
    end

    it "returns false when user has created workshops" do
      workshop = create(:workshop)
      expect(workshop.created_by.deletable?).to be false
    end

    it "returns false when user has created resources" do
      resource = create(:resource)
      expect(resource.created_by.deletable?).to be false
    end
  end

  describe '.search_by_params' do
    let!(:admin_user) { create(:user, :no_basic, email: 'alice@example.com', super_user: true) }
    let!(:regular_user) { create(:user, :no_basic, email: 'bob@example.com', super_user: false) }
    let!(:inactive_user) { create(:user, :no_basic, email: 'carol@example.com', inactive: true) }
    let!(:locked_user) { create(:user, :no_basic, email: 'dave@example.com', locked_at: Time.current) }

    it 'returns all when no params' do
      results = User.search_by_params({})
      expect(results).to include(admin_user, regular_user, inactive_user, locked_user)
    end

    it 'filters by search term matching email' do
      results = User.search_by_params(search: 'alice@example')
      expect(results).to include(admin_user)
      expect(results).not_to include(regular_user)
    end

    it 'filters by search term matching another email' do
      results = User.search_by_params(search: 'bob@example')
      expect(results).to include(regular_user)
      expect(results).not_to include(admin_user)
    end

    it 'filters by super_user' do
      results = User.search_by_params(super_user: 'true')
      expect(results).to include(admin_user)
      expect(results).not_to include(regular_user)
    end

    it 'filters by super_user false' do
      results = User.search_by_params(super_user: 'false')
      expect(results).to include(regular_user, inactive_user)
      expect(results).not_to include(admin_user)
    end

    it 'filters by confirmed true' do
      unconfirmed_user = create(:user, confirmed_at: nil)

      results = User.search_by_params(confirmed: 'true')
      expect(results).to include(admin_user, regular_user)
      expect(results).not_to include(unconfirmed_user)
    end

    it 'filters by legacy inactive accounts' do
      results = User.search_by_params(inactive: 'true')
      expect(results).to include(inactive_user)
      expect(results).not_to include(admin_user, regular_user, locked_user)
    end

    it 'filters by accounts that are not legacy inactive' do
      results = User.search_by_params(inactive: 'false')
      expect(results).to include(admin_user, regular_user, locked_user)
      expect(results).not_to include(inactive_user)
    end

    it 'filters by locked accounts' do
      results = User.search_by_params(locked: 'true')
      expect(results).to include(locked_user)
      expect(results).not_to include(admin_user, regular_user, inactive_user)
    end

    it 'filters by unlocked accounts' do
      results = User.search_by_params(locked: 'false')
      expect(results).to include(admin_user, regular_user, inactive_user)
      expect(results).not_to include(locked_user)
    end

    context 'with and without basic access' do
      let!(:basic_user) { create(:user, :no_basic, confirmed_at: nil) }
      let!(:revoked_user) { create(:user, :no_basic) }
      let!(:no_access_user) { create(:user, :no_basic, confirmed_at: nil) }

      before do
        AccountRoles.grant!(basic_user, :basic)
        AccountRoles.grant!(revoked_user, :basic)
        AccountRoles.end!(revoked_user, :basic, reason: "revoked")
      end

      it 'filters by confirmed false to every unconfirmed user' do
        results = User.search_by_params(confirmed: 'false')
        expect(results).to include(basic_user, no_access_user)
        expect(results).not_to include(admin_user, regular_user)
      end

      it 'filters to invited users' do
        results = User.search_by_params(access: 'invited')
        expect(results).to include(basic_user)
        expect(results).not_to include(revoked_user, admin_user, no_access_user, regular_user, inactive_user, locked_user)
      end

      it 'filters to revoked users' do
        results = User.search_by_params(access: 'revoked')
        expect(results).to contain_exactly(revoked_user)
      end

      it 'filters to users who were never invited' do
        results = User.search_by_params(access: 'never_invited')
        expect(results).to include(admin_user, no_access_user, regular_user, inactive_user, locked_user)
        expect(results).not_to include(basic_user, revoked_user)
      end
    end

    it 'chains search and super_user filters' do
      results = User.search_by_params(search: 'alice', super_user: 'true')
      expect(results).to include(admin_user)
      expect(results).not_to include(regular_user, inactive_user)
    end
  end

  describe ".sorted_by" do
    let!(:zed) { create(:user, email: "zed@example.com", super_user: true) }
    let!(:amy) { create(:user, email: "amy@example.com", confirmed_at: nil) }
    let!(:mel) { create(:user, email: "mel@example.com", locked_at: Time.current) }

    def emails(sort, direction)
      User.where(id: [ zed, amy, mel ]).sorted_by(sort, direction).map(&:email)
    end

    it "sorts by email both ways" do
      expect(emails("email", "asc")).to eq(%w[amy@example.com mel@example.com zed@example.com])
      expect(emails("email", "desc")).to eq(%w[zed@example.com mel@example.com amy@example.com])
    end

    it "sorts by the linked person's name, with unlinked users first ascending" do
      unlinked = create(:user, email: "unlinked@example.com", person: nil)
      zed.update!(person: create(:person, first_name: "Aaron", last_name: "Zed"))
      amy.update!(person: create(:person, first_name: "Zoe", last_name: "Amy"))

      sorted = User.where(id: [ zed, amy, unlinked ]).sorted_by("person", "asc").to_a
      expect(sorted).to eq([ unlinked, zed, amy ])
    end

    it "sorts by confirmation" do
      unconfirmed = create(:user, email: "unconfirmed@example.com", confirmed_at: nil)

      sorted = User.where(id: [ zed, amy, unconfirmed ]).sorted_by("confirmed", "desc").to_a
      expect(sorted.last).to eq(unconfirmed)
    end

    it "sorts by access, breaking ties on email" do
      expect(emails("access", "desc")).to eq(%w[zed@example.com amy@example.com mel@example.com])
    end

    it "sorts by admin, breaking ties on email" do
      expect(emails("admin", "desc")).to eq(%w[zed@example.com amy@example.com mel@example.com])
      expect(emails("admin", "asc")).to eq(%w[amy@example.com mel@example.com zed@example.com])
    end

    it "falls back to name order without a sort" do
      expect(User.sorted_by(nil, "desc").to_sql).to include("ORDER BY `users`.`first_name` ASC, `users`.`last_name` ASC")
    end
  end

  describe ".activity_search" do
    let!(:target) do
      create(:user, :with_person, email: "rudy-login@example.com").tap do |u|
        u.person.update!(
          first_name: "Rudy", last_name: "Hernandez",
          legal_first_name: "Rudolfo",
          email: "rudy@example.com", email_2: "rudy.alt@example.com"
        )
      end
    end
    let!(:other) { create(:user, :with_person, email: "someone-else@example.com") }

    it "returns none for a blank query" do
      expect(User.activity_search("")).to eq(User.none)
    end

    it "matches on person last name" do
      expect(User.activity_search("Hernandez")).to include(target)
      expect(User.activity_search("Hernandez")).not_to include(other)
    end

    it "matches on legal first name" do
      expect(User.activity_search("Rudolfo")).to include(target)
    end

    it "matches on the person's primary and secondary email" do
      expect(User.activity_search("rudy@example.com")).to include(target)
      expect(User.activity_search("rudy.alt@example.com")).to include(target)
    end

    it "matches on the user's login email" do
      expect(User.activity_search("rudy-login@example.com")).to include(target)
    end

    it "matches on the full name" do
      expect(User.activity_search("Rudy Hernandez")).to include(target)
    end

    it "matches on the legal first name with last name" do
      expect(User.activity_search("Rudolfo Hernandez")).to include(target)
    end
  end

  describe "#track_lock_change" do
    it "records when the account was unlocked" do
      user = create(:user, locked_at: 1.day.ago)

      expect(Analytics::LifecycleBuffer).to receive(:push).with(
        hash_including(name: "auth.account_unlocked", properties: hash_including(unlocked_at: kind_of(ActiveSupport::TimeWithZone)))
      )
      allow(Analytics::LifecycleBuffer).to receive(:push)

      user.update!(locked: false)
    end
  end

  describe "#track_password_changed" do
    let(:user) { create(:user, password: "original_password") }

    it "tracks auth.password_changed when encrypted_password changes" do
      expect(Analytics::LifecycleBuffer).to receive(:push).with(
        hash_including(name: "auth.password_changed")
      )

      user.update!(password: "new_secure_password", password_confirmation: "new_secure_password")
    end

    it "does not track when other fields change" do
      expect(Analytics::LifecycleBuffer).not_to receive(:push).with(
        hash_including(name: "auth.password_changed")
      )

      user.update!(first_name: "Updated")
    end
  end

  describe "#create_email_changed_notification" do
    let(:user) { create(:user, email: "old@example.com") }

    it "emails an account_email_changed notice to both the new and previous address" do
      user.skip_reconfirmation!

      expect {
        user.update!(email: "changed@example.com")
      }.to change(Notification, :count).by(2)
        .and have_enqueued_job(NotificationMailerJob).exactly(2).times

      notifications = Notification.where(kind: "account_email_changed", noticeable: user)
      expect(notifications.pluck(:recipient_email)).to contain_exactly("changed@example.com", "old@example.com")
      expect(notifications.pluck(:recipient_role).uniq).to eq([ "person" ])
    end

    it "does not create notification when email does not change" do
      expect {
        user.update!(first_name: "Updated")
      }.not_to change(Notification, :count)
    end
  end

  describe "#track_email_change" do
    let(:user) { create(:user, email: "old@example.com") }

    it "tracks auth.email_changed when email is confirmed" do
      user.skip_reconfirmation!

      expect(Analytics::LifecycleBuffer).to receive(:push).with(
        hash_including(
          name: "auth.email_changed",
          properties: hash_including(changes: { email: { before: "old@example.com", after: "new@example.com" } })
        )
      )

      user.update!(email: "new@example.com")
    end

    it "tracks auth.email_update_requested when unconfirmed_email is set" do
      expect(Analytics::LifecycleBuffer).to receive(:push).with(
        hash_including(
          name: "auth.email_update_requested",
          properties: hash_including(changes: { email: { before: "old@example.com", after: "pending@example.com" } })
        )
      )

      user.email = "pending@example.com"
      user.skip_confirmation_notification!
      user.save!
    end
  end

  describe "#send_confirmation_instructions" do
    let(:mock_mail) { double(deliver_later: true, deliver: true, deliver_now: true) }

    context "when there is no pending email change" do
      let(:user) { create(:user, confirmed_at: nil) }

      before do
        user # force creation before stubbing so on-create confirmation isn't counted
        allow(DeviseMailer).to receive(:confirmation_instructions).and_return(mock_mail)
      end

      it "sends to the current email" do
        user.send_confirmation_instructions

        expect(DeviseMailer).to have_received(:confirmation_instructions)
          .with(user, anything, hash_including(to: user.email))
      end
    end

    context "when there is a pending email change" do
      let(:user) { create(:user) }
      let(:new_email) { "pending@example.com" }

      before do
        user.update_columns(unconfirmed_email: new_email)
        allow(DeviseMailer).to receive(:confirmation_instructions).and_return(mock_mail)
      end

      it "sends to the pending email" do
        user.send_confirmation_instructions

        expect(DeviseMailer).to have_received(:confirmation_instructions)
          .with(user, anything, hash_including(to: new_email))
      end

      it "does not send to the current email" do
        user.send_confirmation_instructions

        expect(DeviseMailer).not_to have_received(:confirmation_instructions)
          .with(user, anything, hash_including(to: user.email))
      end
    end

    context "when a sender is given" do
      let(:user) { create(:user, confirmed_at: nil) }
      let(:sender) { create(:user) }

      before do
        user
        allow(DeviseMailer).to receive(:confirmation_instructions).and_return(mock_mail)
      end

      it "passes the sender id through the mailer opts for attribution" do
        user.send_confirmation_instructions(sender: sender)

        expect(DeviseMailer).to have_received(:confirmation_instructions)
          .with(user, anything, hash_including(sender_id: sender.id))
      end

      it "omits the sender id when none is given" do
        user.send_confirmation_instructions

        expect(DeviseMailer).to have_received(:confirmation_instructions)
          .with(user, anything, hash_excluding(:sender_id))
      end
    end

    context "when part of a bulk invite send" do
      let(:user) { create(:user, confirmed_at: nil) }

      before do
        user
        allow(DeviseMailer).to receive(:confirmation_instructions).and_return(mock_mail)
      end

      it "passes bulk through the mailer opts so the logged communication is flagged" do
        user.send_confirmation_instructions(bulk: true)

        expect(DeviseMailer).to have_received(:confirmation_instructions)
          .with(user, anything, hash_including(bulk: true))
      end

      it "omits bulk for a one-off invite" do
        user.send_confirmation_instructions

        expect(DeviseMailer).to have_received(:confirmation_instructions)
          .with(user, anything, hash_excluding(:bulk))
      end
    end
  end
end
