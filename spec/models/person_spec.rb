require "rails_helper"

RSpec.describe Person, type: :model do
  describe "associations" do
    it { should have_one(:user) }
    it { should belong_to(:created_by).class_name("User").optional(true) }
    it { should belong_to(:updated_by).class_name("User").optional(true) }
    it { should have_many(:affiliations).dependent(:destroy) }
    it { should have_many(:organizations).through(:affiliations) }
    it { should have_many(:addresses) }
    it { should have_many(:contact_methods) }
    it { should have_many(:sectorable_items) }
  end

  describe "name and email normalization" do
    let(:admin) { create(:user, :admin) }

    it "strips leading and trailing whitespace from names and emails" do
      person = create(:person, first_name: "  Jane  ", last_name: "  Doe  ",
                       email: "  jane@test.org  ", email_2: "  jane2@test.org  ",
                       created_by: admin, updated_by: admin)
      expect(person.first_name).to eq("Jane")
      expect(person.last_name).to eq("Doe")
      expect(person.email).to eq("jane@test.org")
      expect(person.email_2).to eq("jane2@test.org")
    end

    it "removes every whitespace character from emails, including non-breaking and zero-width ones" do
      person = create(:person, user: nil, email: "\u00A0jane @test.org\t\n", email_2: "\u200Bjane2@test.org\u3000",
                       created_by: admin, updated_by: admin)

      expect(person.email).to eq("jane@test.org")
      expect(person.email_2).to eq("jane2@test.org")
    end

    it "stores a blank or whitespace-only email as nil" do
      person = create(:person, user: nil, email: "jane@test.org", created_by: admin, updated_by: admin)
      person.update_columns(email: "\u00A0 \t", email_2: "  ")

      person.update!(email: "", email_2: " \u200B")

      expect(person.reload.email).to be_nil
      expect(person.email_2).to be_nil
    end

    it "stores look-alike dashes in names as a plain hyphen" do
      person = create(:person, first_name: "Mary\u2011Kate", last_name: "Rivera\u2013Cole",
                       legal_first_name: "Mary\u2010Katherine", created_by: admin, updated_by: admin)

      expect(person.first_name).to eq("Mary-Kate")
      expect(person.last_name).to eq("Rivera-Cole")
      expect(person.legal_first_name).to eq("Mary-Katherine")
    end

    it "drops a legal first name that matches the first name, ignoring case and whitespace" do
      person = create(:person, first_name: "Mary Ann", legal_first_name: "  mary   ANN ", last_name: "Rivera")

      expect(person.legal_first_name).to be_nil
    end

    it "keeps a legal first name that differs from the first name" do
      person = create(:person, first_name: "Sam", legal_first_name: "Samantha", last_name: "Rivera")

      expect(person.legal_first_name).to eq("Samantha")
    end

    it "strips a middle name and stores a blank one as nil" do
      expect(create(:person, middle_name: "  Ann ").middle_name).to eq("Ann")
      expect(create(:person, middle_name: "  ").middle_name).to be_nil
    end

    it "handles nil values" do
      person = create(:person, user: nil, first_name: "Jane", last_name: "Doe",
                       email: nil, email_2: nil,
                       created_by: admin, updated_by: admin)
      expect(person.email).to be_nil
      expect(person.email_2).to be_nil
    end
  end

  describe "#other_first_name_blank_or_same?" do
    it "is open when blank or holding the first name, and closed when it holds a different name" do
      expect(build(:person, first_name: "Jenny", legal_first_name: nil)).to be_other_first_name_blank_or_same
      expect(build(:person, first_name: "Jenny", legal_first_name: "jenny")).to be_other_first_name_blank_or_same
      expect(build(:person, first_name: "Jenny", legal_first_name: "Jennifer")).not_to be_other_first_name_blank_or_same
    end
  end

  describe "#known_email_type? / #known_email_2_type?" do
    it "counts a work or personal type as known, and unknown or blank as not" do
      expect(build(:person, email_type: "work", email_2_type: "personal")).to have_attributes(known_email_type?: true, known_email_2_type?: true)
      expect(build(:person, email_type: "unknown", email_2_type: nil)).to have_attributes(known_email_type?: false, known_email_2_type?: false)
    end
  end

  describe "validations" do
    it { should validate_presence_of(:first_name) }
    it { should validate_presence_of(:last_name) }

    it { should allow_value("test@example.com").for(:email) }
    it { should allow_value("").for(:email) }
    it { should allow_value(nil).for(:email) }
    it { should_not allow_value("not-an-email").for(:email).with_message("must be a valid email address") }

    it { should allow_value("test@example.com").for(:email_2) }
    it { should allow_value("").for(:email_2) }
    it { should_not allow_value("not-an-email").for(:email_2).with_message("must be a valid email address") }

    describe "an email only on a name collision" do
      it "saves the first person of a name with no email at all" do
        expect(build(:person, user: nil, email: nil)).to be_valid
      end

      it "asks the second person of that name for their own address, naming a free placeholder" do
        create(:person, user: nil, first_name: "Jane", last_name: "Doe", email: nil)
        second = Person.new(first_name: "Jane", last_name: "Doe")

        expect(second).not_to be_valid
        expect(second.errors[:base]).to include(
          "A person named Jane Doe with no email already exists. Give this person their own email " \
          "address so the two can be told apart, or 1@example.com if they truly have none."
        )
      end

      it "accepts the placeholder it named" do
        create(:person, user: nil, first_name: "Jane", last_name: "Doe", email: nil)

        expect(build(:person, first_name: "Jane", last_name: "Doe", email: PlaceholderEmail.first)).to be_valid
      end

      it "names the next placeholder up once the first is taken" do
        create(:person, user: nil, first_name: "Jane", last_name: "Doe", email: nil)
        create(:person, user: nil, first_name: "Jane", last_name: "Doe", email: PlaceholderEmail.first)
        third = Person.new(first_name: "Jane", last_name: "Doe", email: PlaceholderEmail.first)

        expect(third).not_to be_valid
        expect(third.errors[:base].sole).to include("or 2@example.com if they truly have none.")
      end

      it "leaves a different name alone" do
        create(:person, user: nil, first_name: "Jane", last_name: "Doe", email: nil)

        expect(build(:person, user: nil, first_name: "Jane", last_name: "Roe", email: nil)).to be_valid
      end
    end

    it { should allow_value("unknown").for(:email_type) }
    it { should allow_value("unknown").for(:email_2_type) }
    it { should_not allow_value("mailing").for(:email_type) }

    describe "unique_name_and_email_combination" do
      let(:admin) { create(:user, :admin) }

      it "prevents duplicate person with same name and email" do
        create(:person, first_name: "Jane", last_name: "Doe", email: "jane@test.org",
               created_by: admin, updated_by: admin)
        duplicate = build(:person, first_name: "Jane", last_name: "Doe", email: "jane@test.org",
                          created_by: admin, updated_by: admin)
        expect(duplicate).not_to be_valid
        expect(duplicate.errors[:base]).to include(/already exists/)
      end

      it "is case insensitive on name" do
        create(:person, first_name: "Jane", last_name: "Doe", email: "jane@test.org",
               created_by: admin, updated_by: admin)
        duplicate = build(:person, first_name: "JANE", last_name: "DOE", email: "jane@test.org",
                          created_by: admin, updated_by: admin)
        expect(duplicate).not_to be_valid
      end

      it "is case insensitive on email" do
        create(:person, first_name: "Jane", last_name: "Doe", email: "Jane@Test.org",
               created_by: admin, updated_by: admin)
        duplicate = build(:person, first_name: "Jane", last_name: "Doe", email: "jane@test.org",
                          created_by: admin, updated_by: admin)
        expect(duplicate).not_to be_valid
      end

      it "allows same name with different email" do
        create(:person, first_name: "Jane", last_name: "Doe", email: "jane@test.org",
               created_by: admin, updated_by: admin)
        different_email = build(:person, first_name: "Jane", last_name: "Doe", email: "other@test.org",
                                created_by: admin, updated_by: admin)
        expect(different_email).to be_valid
      end

      it "allows same email with different name" do
        create(:person, user: nil, first_name: "Jane", last_name: "Doe", email: "jane@test.org",
               created_by: admin, updated_by: admin)
        different_name = build(:person, user: nil, first_name: "John", last_name: "Smith", email: "jane@test.org",
                               created_by: admin, updated_by: admin)
        expect(different_name).to be_valid
      end

      it "treats blank and nil emails as equivalent" do
        create(:person, user: nil, first_name: "Jane", last_name: "Doe", email: nil,
               created_by: admin, updated_by: admin)
        duplicate = build(:person, first_name: "Jane", last_name: "Doe", email: "",
                          created_by: admin, updated_by: admin)
        expect(duplicate).not_to be_valid
        expect(duplicate.errors[:base].sole).to start_with("A person named Jane Doe with no email already exists")
      end

      it "treats an en dash in the name as the same person" do
        create(:person, first_name: "Jamie", last_name: "Rivera-Cole", email: "jamie@test.org",
               created_by: admin, updated_by: admin)
        duplicate = build(:person, first_name: "Jamie", last_name: "Rivera\u2013Cole", email: "jamie@test.org",
                          created_by: admin, updated_by: admin)
        expect(duplicate).not_to be_valid
      end

      it "is enforced by a unique index when validations are skipped" do
        create(:person, first_name: "Jane", last_name: "Doe", email: "jane@test.org",
               created_by: admin, updated_by: admin)
        duplicate = build(:person, first_name: "jane", last_name: "doe", email: "JANE@test.org",
                          created_by: admin, updated_by: admin)
        expect { duplicate.save(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique, /#{Person::NAME_AND_EMAIL_INDEX}/)
      end

      it "allows updating the existing record itself" do
        person = create(:person, first_name: "Jane", last_name: "Doe", email: "jane@test.org",
                        created_by: admin, updated_by: admin)
        person.bio = "updated"
        expect(person).to be_valid
      end
    end
  end

  describe "primary sector validation (SectorsTaggable)" do
    let(:person) { build(:person) }
    let(:sector_a) { create(:sector, :published) }
    let(:sector_b) { create(:sector, :published) }

    it "is valid with no primary sectors" do
      person.sectorable_items.build(sector: sector_a, is_primary: false)
      person.sectorable_items.build(sector: sector_b, is_primary: false)
      expect(person).to be_valid
    end

    it "is valid with exactly one primary sector" do
      person.sectorable_items.build(sector: sector_a, is_primary: true)
      person.sectorable_items.build(sector: sector_b, is_primary: false)
      expect(person).to be_valid
    end

    it "is invalid with more than one primary sector" do
      person.sectorable_items.build(sector: sector_a, is_primary: true)
      person.sectorable_items.build(sector: sector_b, is_primary: true)
      expect(person).not_to be_valid
      expect(person.errors[:base]).to include("Only one sector can be marked as primary")
    end

    it "ignores sectorable_items marked for destruction" do
      person.sectorable_items.build(sector: sector_a, is_primary: true)
      doomed = person.sectorable_items.build(sector: sector_b, is_primary: true)
      doomed.mark_for_destruction
      expect(person).to be_valid
    end
  end

  describe "#sectorable_items_primary_first" do
    it "orders the primary sector first, then the rest alphabetically" do
      person = create(:person)
      zebra = create(:sector, :published, name: "Zebra")
      apple = create(:sector, :published, name: "Apple")
      mango = create(:sector, :published, name: "Mango")
      person.sectorable_items.create!(sector: zebra, is_primary: false)
      person.sectorable_items.create!(sector: mango, is_primary: true)
      person.sectorable_items.create!(sector: apple, is_primary: false)

      person.reload
      expect(person.sectorable_items_primary_first.map { |si| si.sector.name }).to eq(%w[Mango Apple Zebra])
    end
  end

  describe "profile defaults" do
    let(:person) { Person.new }

    it "shows the first name and last initial" do
      expect(person.display_name_preference).to eq("first_name_last_initial")
    end

    it "hides pronouns, email, phone, and social media" do
      expect(person).to have_attributes(profile_show_pronouns: false, profile_show_email: false, profile_show_phone: false, profile_show_social_media: false)
    end

    it "shows the rest of the profile" do
      expect(person).to have_attributes(
        profile_show_member_since: true,
        profile_show_events_registered: true,
        profile_show_workshop_variations: true,
        profile_show_affiliations: true,
        profile_show_resources: true,
        profile_show_workshops: true,
        profile_show_sectors: true,
        profile_show_stories: true,
        profile_show_bio: true,
        profile_show_age_ranges: true,
        profile_show_credentials: true
      )
    end
  end

  describe "#name" do
    let(:person) { build(:person, first_name: "Jane", last_name: "Doe") }

    context "when display_name_preference is full_name" do
      it "returns the full name" do
        person.display_name_preference = "full_name"
        expect(person.name).to eq("Jane Doe")
      end
    end

    context "when display_name_preference is first_name_last_initial" do
      it "returns first name and last initial" do
        person.display_name_preference = "first_name_last_initial"
        expect(person.name).to eq("Jane D.")
      end
    end

    context "when display_name_preference is first_name_only" do
      it "returns only the first name" do
        person.display_name_preference = "first_name_only"
        expect(person.name).to eq("Jane")
      end
    end

    context "when display_name_preference is last_name_only" do
      it "returns only the last name" do
        person.display_name_preference = "last_name_only"
        expect(person.name).to eq("Doe")
      end
    end

    it "is unaffected by anonymous_contributions" do
      person.display_name_preference = "full_name"
      person.anonymous_contributions = true
      expect(person.name).to eq("Jane Doe")
    end
  end

  describe "#pay_customer_name" do
    it "uses the full name not display preference" do
      person = build(:person, first_name: "Jane", last_name: "Doe", display_name_preference: "first_name_last_initial")

      expect(person.name).to eq("Jane D.")
      expect(person.pay_customer_name).to eq("Jane Doe")
    end
  end

  describe ".displayed_name_like" do
    let!(:full) { create(:person, first_name: "Wilhelmina", last_name: "Thornquist", display_name_preference: "full_name") }
    let!(:initialled) { create(:person, first_name: "Octavia", last_name: "Brambleton", display_name_preference: "first_name_last_initial") }

    it "matches first, last, and full names when the full name shows" do
      expect(described_class.displayed_name_like("wilhelmina")).to include(full)
      expect(described_class.displayed_name_like("Thornquist")).to include(full)
      expect(described_class.displayed_name_like("Wilhelmina Thornquist")).to include(full)
    end

    it "matches the name as an initialled credit shows it" do
      expect(described_class.displayed_name_like("Octavia B.")).to include(initialled)
    end

    it "does not match a last name the preference hides" do
      expect(described_class.displayed_name_like("Brambleton")).not_to include(initialled)
    end

    it "matches nothing for a blank query" do
      expect(described_class.displayed_name_like(" ")).to be_empty
    end
  end

  describe "display_name_preference validation" do
    it "accepts each allowed value" do
      Person::DISPLAY_NAME_PREFERENCES.each do |value|
        expect(build(:person, display_name_preference: value)).to be_valid
      end
    end

    it "rejects blank" do
      expect(build(:person, display_name_preference: nil)).not_to be_valid
      expect(build(:person, display_name_preference: "")).not_to be_valid
    end

    it "is required by the database" do
      person = create(:person)
      expect { person.update_column(:display_name_preference, nil) }.to raise_error(ActiveRecord::NotNullViolation)
    end

    it "rejects anything else" do
      person = build(:person, display_name_preference: "anonymous")
      expect(person).not_to be_valid
      expect(person.errors[:display_name_preference]).to be_present
    end
  end

  describe "#participant_credit?" do
    let(:person) { create(:person) }

    it "is true for the participant stand-in chosen in settings" do
      Setting.create!(participant_credit_person: person)

      expect(person.participant_credit?).to be(true)
    end

    it "is false for everyone else" do
      Setting.create!(participant_credit_person: create(:person))

      expect(person.participant_credit?).to be(false)
    end

    it "is false when no stand-in is chosen" do
      expect(person.participant_credit?).to be(false)
    end
  end

  describe "#effective_author_credit_preference" do
    let(:person) { build(:person, display_name_preference: "first_name_only") }

    it "is the display name preference by default" do
      expect(person.effective_author_credit_preference).to eq("first_name_only")
    end

    it "is anonymous when contributions are anonymous, whatever the format" do
      person.anonymous_contributions = true
      expect(person.effective_author_credit_preference).to eq("anonymous")
    end
  end

  describe "#published?" do
    let(:person) { create(:person, profile_is_searchable: true) }

    context "when person is searchable with an active affiliation" do
      before { create(:affiliation, :facilitator, person: person, inactive: false, end_date: nil) }

      it "returns true" do
        expect(person.published?).to be true
      end
    end

    context "when person is searchable but has no affiliations" do
      it "returns false" do
        expect(person.published?).to be false
      end
    end

    context "when person is searchable but only has inactive affiliations" do
      before { create(:affiliation, person: person, inactive: true, end_date: nil) }

      it "returns false" do
        expect(person.published?).to be false
      end
    end

    context "when person is searchable but affiliation has past end date" do
      before { create(:affiliation, person: person, inactive: false, end_date: 1.day.ago) }

      it "returns false" do
        expect(person.published?).to be false
      end
    end

    context "when person is not searchable" do
      let(:person) { create(:person, profile_is_searchable: false) }
      before { create(:affiliation, person: person, inactive: false) }

      it "returns false" do
        expect(person.published?).to be false
      end
    end

    context "when the only active affiliation is a non-facilitator role" do
      before { create(:affiliation, person: person, title: "Counselor", inactive: false, end_date: nil) }

      it "returns false — only active facilitators are published" do
        expect(person.published?).to be false
      end
    end

    context "when person is deceased" do
      let(:person) { create(:person, profile_is_searchable: true, deceased: true) }
      before { create(:affiliation, :facilitator, person: person, inactive: false, end_date: nil) }

      it "returns false" do
        expect(person.published?).to be false
      end
    end
  end

  describe ".with_active_facilitator_affiliations" do
    let!(:person_with_active) { create(:person) }
    let!(:person_with_inactive) { create(:person) }
    let!(:person_non_facilitator) { create(:person) }
    let!(:person_without) { create(:person) }

    before do
      create(:affiliation, :facilitator, person: person_with_active, inactive: false, end_date: nil)
      create(:affiliation, :facilitator, person: person_with_inactive, inactive: true, end_date: nil)
      create(:affiliation, person: person_non_facilitator, title: "Counselor", inactive: false, end_date: nil)
    end

    it "includes people with an active facilitator affiliation" do
      expect(Person.with_active_facilitator_affiliations).to include(person_with_active)
    end

    it "excludes people with only inactive affiliations" do
      expect(Person.with_active_facilitator_affiliations).not_to include(person_with_inactive)
    end

    it "excludes people whose only active affiliation is a non-facilitator role" do
      expect(Person.with_active_facilitator_affiliations).not_to include(person_non_facilitator)
    end

    it "excludes people with no affiliations" do
      expect(Person.with_active_facilitator_affiliations).not_to include(person_without)
    end
  end

  describe "#full_name" do
    it "returns first and last name" do
      person = build(:person, first_name: "Jane", last_name: "Doe")
      expect(person.full_name).to eq("Jane Doe")
    end
  end

  describe "#full_name_noting_deceased" do
    it "adds (deceased) for a deceased person" do
      expect(build(:person, first_name: "Jane", last_name: "Doe", deceased: true).full_name_noting_deceased).to eq("Jane Doe (deceased)")
    end

    it "is the plain full name otherwise" do
      expect(build(:person, first_name: "Jane", last_name: "Doe").full_name_noting_deceased).to eq("Jane Doe")
    end

    it "labels admin search results" do
      person = build(:person, first_name: "Jane", last_name: "Doe", email: "jane@example.com", deceased: true)

      expect(person.remote_search_label[:label]).to eq("Jane Doe (deceased) (jane@example.com)")
    end
  end

  describe "#phone_number" do
    let(:person) { create(:person) }

    def add_phone(value, primary: false, inactive: false, kind: "phone")
      ContactMethod.create!(contactable: person, kind: kind, value: value, primary: primary, inactive: inactive)
    end

    # The same answer whether the caller preloaded contact_methods or not — the
    # loaded branch exists only to spare a query per row on rosters and exports.
    def phone_numbers
      [ person.reload.phone_number, Person.includes(:contact_methods).find(person.id).phone_number ]
    end

    it "returns nil with no phone on file" do
      add_phone("nope", kind: "sms")
      expect(phone_numbers).to all(be_nil)
    end

    it "prefers the primary phone over the others" do
      add_phone("555-0001")
      add_phone("555-0002", primary: true)
      expect(phone_numbers).to all(eq("555-0002"))
    end

    it "falls back to the first phone when none is primary" do
      add_phone("555-0001")
      add_phone("555-0002")
      expect(phone_numbers).to all(eq("555-0001"))
    end

    it "ignores inactive phones, including an inactive primary" do
      add_phone("555-0001", primary: true, inactive: true)
      add_phone("555-0002")
      expect(phone_numbers).to all(eq("555-0002"))
    end
  end

  describe "#preferred_email" do
    it "prefers the login email, then the record email, then the secondary" do
      on_login = create(:person, user: create(:user, email: "login@example.com"), email: "record@example.com")
      on_record = create(:person, user: nil, email: "record@example.com", email_2: "second@example.com")
      on_second = create(:person, user: nil, email: nil, email_2: "second@example.com")

      expect(on_login.preferred_email).to eq("login@example.com")
      expect(on_record.preferred_email).to eq("record@example.com")
      expect(on_second.preferred_email).to eq("second@example.com")
    end

    it "falls through the no-email placeholder to the secondary email" do
      person = create(:person, user: nil, email: PlaceholderEmail.first, email_2: "second@example.com")

      expect(person.preferred_email).to eq("second@example.com")
    end

    it "is nil when the placeholder is the only address" do
      person = create(:person, user: nil, email: PlaceholderEmail.first, email_2: nil)

      expect(person.preferred_email).to be_nil
      expect(person.email).to eq(PlaceholderEmail.first)
    end
  end

  describe ".placeholder_email" do
    it "finds only the people marked as having no address" do
      marked = create(:person, user: nil, email: PlaceholderEmail.first)
      create(:person, user: nil, email: "real@example.com")
      create(:person, user: nil, email: nil)

      expect(Person.placeholder_email).to contain_exactly(marked)
    end
  end

  describe "#primary_organization" do
    let(:person) { create(:person) }

    it "returns the most recently updated active organization" do
      org1 = create(:organization)
      org2 = create(:organization)
      create(:affiliation, person: person, organization: org1, inactive: false, end_date: nil, updated_at: 1.day.ago)
      create(:affiliation, person: person, organization: org2, inactive: false, end_date: nil, updated_at: Time.current)
      expect(person.primary_organization).to eq(org2)
    end

    it "returns nil when no active affiliations exist" do
      create(:affiliation, person: person, inactive: true)
      expect(person.primary_organization).to be_nil
    end

    it "returns nil when person has no affiliations" do
      expect(person.primary_organization).to be_nil
    end
  end

  describe "user association" do
    it "links to a user" do
      person = create(:person)
      expect(person.user).to be_a(User)
    end

    it "can exist without a user" do
      admin = create(:user, :admin)
      person = Person.create!(first_name: "Solo", last_name: "Person", email: "solo@example.com",
                              created_by: admin, updated_by: admin)
      expect(person.user).to be_nil
    end

    it "returns the most recently updated login when several point at the person" do
      person = create(:person, user: nil)
      create(:user, person: person, updated_at: 2.days.ago)
      recent = create(:user, person: person, updated_at: 1.hour.ago)
      create(:user, person: person, updated_at: 1.week.ago)

      expect(person.reload.user).to eq(recent)
    end
  end

  describe '.search_by_params' do
    let(:org_alpha) { create(:organization, name: "Alpha Center") }
    let(:org_beta) { create(:organization, name: "Beta Foundation") }

    let!(:person_alice) do
      create(:person, first_name: 'Alice', last_name: 'Smith', email: 'alice@example.com').tap do |p|
        create(:affiliation, :facilitator, person: p, organization: org_alpha)
      end
    end

    let!(:person_bob) do
      create(:person, first_name: 'Bob', last_name: 'Jones', email: 'bob@example.com').tap do |p|
        create(:affiliation, :facilitator, person: p, organization: org_beta)
      end
    end

    it 'returns all when no params' do
      results = Person.search_by_params({})
      expect(results).to include(person_alice, person_bob)
    end

    it 'filters by name_email matching name' do
      results = Person.search_name_email('Alice')
      expect(results).to include(person_alice)
      expect(results).not_to include(person_bob)
    end

    it 'filters by name_email matching legal first name' do
      person_carol = create(:person, first_name: 'Carol', legal_first_name: 'Caroline', last_name: 'White')

      results = Person.search_name_email('Caroline')
      expect(results).to include(person_carol)
      expect(results).not_to include(person_alice, person_bob)
    end

    it 'filters by name_email matching email' do
      results = Person.search_name_email('bob@example')
      expect(results).to include(person_bob)
      expect(results).not_to include(person_alice)
    end

    it 'search_name_email matches names and emails' do
      expect(Person.search_name_email('Alice')).to include(person_alice)
      expect(Person.search_name_email('alice@example')).to include(person_alice)
    end

    describe 'names and emails from change requests' do
      before do
        create(:profile_change_request, :primary_email, person: person_alice, requested_value: 'fresh@newmail.org')
        create(:profile_change_request, :other, person: person_alice, details: 'Please start using (Winterbourne) as my last name.')
      end

      %i[matching_name_email remote_search].each do |search|
        it "#{search} finds a requested email or name, alone or with a name on file" do
          [ 'fresh@newmail', 'winterbourne', 'Alice Winterbourne', '"Alice" fresh@newmail.org' ].each do |query|
            expect(Person.public_send(search, query, with_requests: true)).to contain_exactly(person_alice)
          end
        end

        it "#{search} still matches what is on file, and needs every word to match" do
          expect(Person.public_send(search, 'bob@example', with_requests: true)).to contain_exactly(person_bob)
          expect(Person.public_send(search, 'Bob Winterbourne', with_requests: true)).to be_empty
        end

        it "#{search} keeps the filters it is chained onto" do
          expect(Person.where(id: person_bob.id).public_send(search, 'winterbourne', with_requests: true)).to be_empty
        end

        it "#{search} finds resolved and declined requests" do
          ProfileChangeRequest.find_by(field: 'primary_email').update_columns(status: 'declined')
          expect(Person.public_send(search, 'fresh@newmail', with_requests: true)).to include(person_alice)
        end

        it "#{search} finds the old and new names in a logged name change, but not its labels" do
          create(:profile_change_request, :resolved, person: person_bob, field: 'name', requested_value: nil,
                 details: "First name: (blank) → Mary Jo\nMiddle name: Quentin → (blank)\nLast name: Smith-Oakes → Thistlewood")

          [ 'Quentin', 'thistle', 'Oakes', 'mary jo', 'Bob Thistlewood' ].each { |query| expect(Person.public_send(search, query, with_requests: true)).to include(person_bob), query }
          [ 'Middle', 'Las', 'nam', 'blan', 'histlewood' ].each { |query| expect(Person.public_send(search, query, with_requests: true)).not_to include(person_bob), query }
        end

        it "#{search} skips mid-word prose, affiliation requests and regex characters" do
          create(:profile_change_request, person: person_bob, details: 'Zebulon is my new supervisor')

          [ 'tart', 'Zebulon', '.*', '(' ].each { |query| expect(Person.public_send(search, query, with_requests: true)).to be_empty }
        end
      end

      it 'leaves change requests out unless the caller asks for them' do
        expect(Person.matching_name_email('winterbourne')).to be_empty
        expect(Person.remote_search('fresh@newmail')).to be_empty
        expect(Person.search_by_params(shared_contact_info: 'fresh@newmail')).to be_empty
      end
    end

    it 'filters by shared_contact_info matching a full name' do
      results = Person.search_by_params(shared_contact_info: 'Alice Smith')
      expect(results).to include(person_alice)
      expect(results).not_to include(person_bob)
    end

    it 'filters by shared_contact_info matching a shared email but not a hidden one' do
      person_alice.update!(email: 'alice@example.com', profile_show_email: false)
      person_bob.update!(profile_show_email: true)

      expect(Person.search_by_params(shared_contact_info: 'bob@example')).to include(person_bob)
      expect(Person.search_by_params(shared_contact_info: 'alice@example')).not_to include(person_alice)
    end

    it 'search_contact matches a contact method' do
      create(:contact_method, contactable: person_alice, value: '555-0199')

      expect(Person.search_contact('555-0199')).to include(person_alice)
      expect(Person.search_contact('555-0199')).not_to include(person_bob)
    end

    it 'search_contact matches an inactive contact method' do
      create(:contact_method, contactable: person_alice, value: '555-0199', inactive: true)

      expect(Person.search_contact('555-0199')).to include(person_alice)
    end

    it 'search_contact matches an address' do
      create(:address, addressable: person_bob, street_address: '123 Hiddenway', city: 'Portland')

      expect(Person.search_contact('Hiddenway')).to include(person_bob)
    end

    it 'search_contact supports attribute prefixes' do
      create(:address, addressable: person_bob, street_address: '123 Hiddenway', city: 'Portland')
      create(:contact_method, contactable: person_alice, value: '555-0199')

      expect(Person.search_contact('city:portland')).to include(person_bob)
      expect(Person.search_contact('city:portland')).not_to include(person_alice)
      expect(Person.search_contact('phone:555')).to include(person_alice)
    end

    it 'filters by shared_contact_info treating a quoted phrase as one term' do
      person_mary = create(:person, first_name: 'Mary Ann', last_name: 'Lee')

      expect(Person.search_by_params(shared_contact_info: '"Mary Ann"')).to contain_exactly(person_mary)
      expect(Person.search_by_params(shared_contact_info: "'Mary Ann' Lee")).to contain_exactly(person_mary)
    end

    it 'filters by shared_contact_info requiring every term to match' do
      expect(Person.search_by_params(shared_contact_info: 'Alice Jones')).to be_empty
    end

    %w[first_name_last_initial first_name_only].each do |preference|
      it "skips the last name when the display preference is #{preference}" do
        person_alice.update!(display_name_preference: preference)

        expect(Person.search_by_params(shared_contact_info: 'Smith')).not_to include(person_alice)
        expect(Person.search_by_params(shared_contact_info: 'Alice')).to include(person_alice)
      end
    end

    it 'skips the first name when the display preference is last_name_only' do
      person_alice.update!(display_name_preference: 'last_name_only', profile_show_email: false)

      expect(Person.search_by_params(shared_contact_info: 'Alice')).not_to include(person_alice)
      expect(Person.search_by_params(shared_contact_info: 'Smith')).to include(person_alice)
    end

    it 'filters by name_email matching an email the person hides' do
      person_alice.update!(email: 'alice@example.com', profile_show_email: false)

      expect(Person.search_name_email('alice@example')).to include(person_alice)
    end

    %w[first_name_last_initial first_name_only].each do |preference|
      it "filters by name_email matching the last name when the display preference is #{preference}" do
        person_alice.update!(display_name_preference: preference)

        expect(Person.search_name_email('Smith')).to include(person_alice)
      end
    end

    it 'filters by name_email matching the first name when the display preference is last_name_only' do
      person_alice.update!(display_name_preference: 'last_name_only', profile_show_email: false)

      expect(Person.search_name_email('Alice')).to include(person_alice)
    end

    it 'chains shared_contact_info and organization_name' do
      results = Person.search_by_params(shared_contact_info: 'Alice', organization_name: 'Alpha')
      expect(results).to include(person_alice)
      expect(results).not_to include(person_bob)
    end

    it 'filters by organization_name' do
      results = Person.search_by_params(organization_name: 'Alpha')
      expect(results).to include(person_alice)
      expect(results).not_to include(person_bob)
    end

    it 'chains the name search onto a search_by_params filter, the way the index does' do
      results = Person.search_by_params(organization_name: 'Alpha').search_name_email('Alice')
      expect(results).to include(person_alice)
      expect(results).not_to include(person_bob)
    end

    it 'chains with_active_facilitator_affiliations and organization_name without an ambiguous end_date error' do
      expect {
        Person.with_active_facilitator_affiliations.search_by_params(organization_name: 'Alpha').to_a
      }.not_to raise_error
    end

    context "role: sector_leader" do
      let(:sector) { create(:sector) }

      before do
        person_alice.sectorable_items.create!(sector: sector, is_leader: true)
        person_bob.sectorable_items.create!(sector: sector, is_leader: false)
      end

      it "returns only people who lead a sector" do
        results = Person.search_by_params(role: "sector_leader")
        expect(results).to include(person_alice)
        expect(results).not_to include(person_bob)
      end

      it "returns a person once even when they lead several sectors" do
        person_alice.sectorable_items.create!(sector: create(:sector), is_leader: true)
        results = Person.search_by_params(role: "sector_leader")
        expect(results.to_a.count(person_alice)).to eq(1)
      end

      it "ignores the filter when role is blank" do
        results = Person.search_by_params(role: "")
        expect(results).to include(person_alice, person_bob)
      end
    end

    context "role: story_author" do
      it "returns only people who authored a published story" do
        create(:story, :published, author: person_alice)
        create(:story, :unpublished, author: person_bob)
        results = Person.search_by_params(role: "story_author")
        expect(results).to include(person_alice)
        expect(results).not_to include(person_bob)
      end

      it "finds a published story's co-author, but not a draft's" do
        create(:story, :published, author: create(:person), co_author: person_alice)
        create(:story, :unpublished, author: create(:person), co_author: person_bob)

        results = Person.search_by_params(role: "story_author")

        expect(results).to include(person_alice)
        expect(results).not_to include(person_bob)
      end
    end

    context "role: blog_contributor" do
      it "returns only people flagged as blog contributors" do
        person_bob.update!(blog_contributor: true)
        results = Person.search_by_params(role: "blog_contributor")
        expect(results).to include(person_bob)
        expect(results).not_to include(person_alice)
      end
    end

    context "role: workshop_author" do
      it "returns only people who authored a published workshop" do
        create(:workshop, :published, author: person_alice)
        create(:workshop, :unpublished, author: person_bob)
        results = Person.search_by_params(role: "workshop_author")
        expect(results).to include(person_alice)
        expect(results).not_to include(person_bob)
      end
    end

    context "role: workshop_variation_author" do
      it "returns only people who authored a published workshop variation" do
        create(:workshop_variation, :published, author: person_bob)
        create(:workshop_variation, :unpublished, author: person_alice)
        results = Person.search_by_params(role: "workshop_variation_author")
        expect(results).to include(person_bob)
        expect(results).not_to include(person_alice)
      end

      it "leaves out the submitter of a variation that names no author" do
        create(:workshop_variation, :published, author: nil, created_by: create(:user, person: person_bob))

        expect(Person.search_by_params(role: "workshop_variation_author")).not_to include(person_bob)
      end
    end

    context "role: workshop_log_author" do
      it "returns only people credited as a workshop log author" do
        create(:workshop_log, author: person_alice)
        results = Person.search_by_params(role: "workshop_log_author")
        expect(results).to include(person_alice)
        expect(results).not_to include(person_bob)
      end

      it "matches the credited author, not whoever logged it" do
        logger = create(:user, person: person_bob)
        create(:workshop_log, created_by: logger, author: person_alice)

        results = Person.search_by_params(role: "workshop_log_author")

        expect(results).to include(person_alice)
        expect(results).not_to include(person_bob)
      end

      it "leaves out the logger of a log that names no author" do
        create(:workshop_log, author: nil, created_by: create(:user, person: person_bob))

        expect(Person.search_by_params(role: "workshop_log_author")).not_to include(person_bob)
      end
    end

    {
      "community_news_author" => :community_news,
      "resource_author" => :resource,
      "video_author" => :video_recording
    }.each do |role, factory|
      context "role: #{role}" do
        it "returns only people who authored published work" do
          create(factory, :published, title: "Published piece", author: person_alice)
          create(factory, :unpublished, title: "Draft piece", author: person_bob)

          results = Person.search_by_params(role: role)

          expect(results).to include(person_alice)
          expect(results).not_to include(person_bob)
        end
      end
    end

    context "role: spotlighted_facilitator" do
      it "returns only people spotlighted in a published story" do
        create(:story, :published, author: create(:person), spotlighted_facilitator: person_alice)
        create(:story, :unpublished, author: create(:person), spotlighted_facilitator: person_bob)

        results = Person.search_by_params(role: "spotlighted_facilitator")

        expect(results).to include(person_alice)
        expect(results).not_to include(person_bob)
      end
    end

    context "role: idea_submitter" do
      %i[story_idea workshop_idea workshop_variation_idea].each do |factory|
        it "finds the author of a #{factory.to_s.humanize.downcase}, not whoever entered it" do
          create(factory, author: person_alice, created_by: create(:user, person: person_bob))

          results = Person.search_by_params(role: "idea_submitter")

          expect(results).to include(person_alice)
          expect(results).not_to include(person_bob)
        end

        it "falls back to the submitting account when a #{factory.to_s.humanize.downcase} names no author" do
          create(factory, author: nil, created_by: create(:user, person: person_bob))

          results = Person.search_by_params(role: "idea_submitter")

          expect(results).to include(person_bob)
          expect(results).not_to include(person_alice)
        end
      end
    end

    it "handles every role the filter offers" do
      unfiltered = Person.all.to_sql
      Person::ROLE_FILTER_OPTIONS.each do |label, role|
        expect(Person.by_role(role).to_sql).not_to eq(unfiltered), "#{label} doesn't filter"
      end
    end

    it "combines a role with another filter" do
      organization = create(:organization)
      create(:affiliation, person: person_alice, organization: organization)
      [ person_alice, person_bob ].each { |person| create(:workshop_idea, author: person) }

      results = Person.search_by_params(role: "idea_submitter", organization_id: organization.id)

      expect(results).to contain_exactly(person_alice)
    end

    context "facilitator_status" do
      # person_alice and person_bob each already have one active facilitator affiliation.

      it "active: includes people with a currently-active facilitator affiliation" do
        results = Person.search_by_params(facilitator_status: "active")
        expect(results).to include(person_alice, person_bob)
      end

      it "active: excludes people whose only facilitator affiliation starts in the future" do
        upcoming = create(:person, first_name: "Upcoming", last_name: "Fac")
        create(:affiliation, person: upcoming, type: "facilitator", start_date: 1.month.from_now, end_date: nil)

        results = Person.search_by_params(facilitator_status: "active")
        expect(results).not_to include(upcoming)
      end

      it "upcoming: includes people whose facilitator affiliation has not yet started" do
        upcoming = create(:person, first_name: "Upcoming", last_name: "Fac")
        create(:affiliation, person: upcoming, type: "facilitator", start_date: 1.month.from_now, end_date: nil)

        results = Person.search_by_params(facilitator_status: "upcoming")
        expect(results).to include(upcoming)
        expect(results).not_to include(person_alice)
      end

      it "upcoming and active both include someone active at one org and upcoming at another" do
        both = create(:person, first_name: "Both", last_name: "Fac")
        create(:affiliation, person: both, type: "facilitator", start_date: 1.year.ago, end_date: nil)
        create(:affiliation, person: both, type: "facilitator", start_date: 1.month.from_now, end_date: nil)

        expect(Person.search_by_params(facilitator_status: "upcoming")).to include(both)
        expect(Person.search_by_params(facilitator_status: "active")).to include(both)
      end

      it "inactive: includes people whose facilitator affiliations are all inactive" do
        lapsed = create(:person, first_name: "Lapsed", last_name: "Fac")
        create(:affiliation, person: lapsed, type: "facilitator", end_date: 1.year.ago)

        results = Person.search_by_params(facilitator_status: "inactive")
        expect(results).to include(lapsed)
        expect(results).not_to include(person_alice)
      end

      it "inactive: includes people with no facilitator affiliation (never active)" do
        member = create(:person, first_name: "Member", last_name: "Only")
        create(:affiliation, person: member, title: "Counselor", end_date: nil)
        never_affiliated = create(:person, first_name: "Never", last_name: "Affiliated")

        results = Person.search_by_params(facilitator_status: "inactive")
        expect(results).to include(member, never_affiliated)
        expect(results).not_to include(person_alice)
      end

      it "inactive: includes an upcoming (not-yet-started) facilitator — the not-active umbrella" do
        upcoming = create(:person, first_name: "Upcoming", last_name: "Fac")
        create(:affiliation, person: upcoming, type: "facilitator", start_date: 1.month.from_now, end_date: nil)

        results = Person.search_by_params(facilitator_status: "inactive")
        expect(results).to include(upcoming)
      end

      it "boomerang: includes people whose active term began after an earlier term ended" do
        returnee = create(:person, first_name: "Returnee", last_name: "Fac")
        create(:affiliation, person: returnee, type: "facilitator",
                             start_date: 5.years.ago, end_date: 3.years.ago)
        create(:affiliation, person: returnee, type: "facilitator",
                             start_date: 1.year.ago, end_date: nil)

        results = Person.search_by_params(facilitator_status: "boomerang")
        expect(results).to include(returnee)
        expect(results).not_to include(person_alice)
      end

      it "boomerang: excludes people serving two orgs concurrently who never left" do
        concurrent = create(:person, first_name: "Concurrent", last_name: "Fac")
        create(:affiliation, person: concurrent, type: "facilitator",
                             start_date: 5.years.ago, end_date: nil)
        create(:affiliation, person: concurrent, type: "facilitator",
                             start_date: 1.year.ago, end_date: nil)

        results = Person.search_by_params(facilitator_status: "boomerang")
        expect(results).not_to include(concurrent)
      end

      it "boomerang: excludes a continuous term overlapping a since-ended second org" do
        overlapper = create(:person, first_name: "Overlap", last_name: "Fac")
        create(:affiliation, person: overlapper, type: "facilitator",
                             start_date: 5.years.ago, end_date: nil)
        create(:affiliation, person: overlapper, type: "facilitator",
                             start_date: 3.years.ago, end_date: 1.year.ago)

        results = Person.search_by_params(facilitator_status: "boomerang")
        expect(results).not_to include(overlapper)
      end

      it "formerly_active: includes people whose facilitator term ended and none is active" do
        former = create(:person, first_name: "Former", last_name: "Fac")
        create(:affiliation, person: former, type: "facilitator", end_date: 1.year.ago)

        results = Person.search_by_params(facilitator_status: "formerly_active")
        expect(results).to include(former)
        expect(results).not_to include(person_alice)
      end
    end

    context "topic_subscription_type_id" do
      let(:topic) { create(:topic_subscription_type) }

      it "returns people with an active subscription to the topic" do
        create(:topic_subscription, person: person_alice, topic_subscription_type: topic)
        results = Person.search_by_params(topic_subscription_type_id: topic.id)
        expect(results).to include(person_alice)
        expect(results).not_to include(person_bob)
      end

      it "excludes people whose subscription to the topic is unsubscribed" do
        create(:topic_subscription, :unsubscribed, person: person_bob, topic_subscription_type: topic)
        results = Person.search_by_params(topic_subscription_type_id: topic.id)
        expect(results).not_to include(person_bob)
      end
    end

    context "age_range_ids" do
      let(:age_type) { create(:category_type, name: "AgeRange", published: true) }
      let(:teens) { create(:category, :published, name: "Teens", category_type: age_type) }
      let(:seniors) { create(:category, :published, name: "Seniors", category_type: age_type) }

      it "returns only people tagged with the named age range" do
        person_alice.categorizable_items.create!(category: teens)
        person_bob.categorizable_items.create!(category: seniors)

        results = Person.search_by_params(age_range_ids: [ teens.id ])
        expect(results).to include(person_alice)
        expect(results).not_to include(person_bob)
      end

      it "ignores an ID that isn't an age range category" do
        other_type = create(:category_type, name: "Setting", published: true)
        setting = create(:category, :published, name: "Outdoors", category_type: other_type)
        person_bob.categorizable_items.create!(category: setting)

        results = Person.search_by_params(age_range_ids: [ setting.id ])
        expect(results).not_to include(person_bob)
      end
    end
  end

  describe ".published" do
    let!(:searchable_with_active) do
      person = create(:person, profile_is_searchable: true)
      create(:affiliation, :facilitator, person: person, inactive: false, end_date: nil)
      person
    end

    let!(:searchable_without_active) do
      create(:person, profile_is_searchable: true)
    end

    let!(:not_searchable_with_active) do
      person = create(:person, profile_is_searchable: false)
      create(:affiliation, :facilitator, person: person, inactive: false, end_date: nil)
      person
    end

    it "includes searchable people with active affiliations" do
      expect(Person.published).to include(searchable_with_active)
    end

    it "excludes searchable people without active affiliations" do
      expect(Person.published).not_to include(searchable_without_active)
    end

    it "excludes non-searchable people even with active affiliations" do
      expect(Person.published).not_to include(not_searchable_with_active)
    end

    it "excludes deceased people while keeping their own searchable setting" do
      deceased = create(:person, profile_is_searchable: true, deceased: true)
      create(:affiliation, :facilitator, person: deceased, inactive: false, end_date: nil)

      expect(Person.published).not_to include(deceased)
      expect(deceased.reload.profile_is_searchable).to be true
    end
  end

  describe "deceased" do
    let(:person) { create(:person) }

    it "locks the login when marked deceased" do
      person.update!(deceased: true)

      expect(person.user.reload).to be_access_locked
    end

    it "sends no unlock email when locking" do
      expect { person.update!(deceased: true) }.not_to change { ActionMailer::Base.deliveries.count }
    end

    it "leaves the login locked when unmarked" do
      person.update!(deceased: true)
      person.update!(deceased: false)

      expect(person.user.reload).to be_access_locked
    end

    it "requires the flag for a date of death" do
      person.deceased_on = Date.current

      expect(person).not_to be_valid
      expect(person.errors[:deceased_on]).to include("needs Deceased checked")
    end

    it "rejects a future date of death" do
      person.assign_attributes(deceased: true, deceased_on: Date.tomorrow)

      expect(person).not_to be_valid
      expect(person.errors[:deceased_on]).to include("can't be in the future")
    end
  end

  describe "Other form responses" do
    let(:person) { create(:person) }

    describe "#other_sector_responses" do
      it "returns the person's visible sector OtherResponses" do
        create(:other_response, owner: person, kind: "sector", text: "Equine therapy")
        create(:other_response, :kept, owner: person, kind: "sector", text: "Music therapy")

        expect(person.other_sector_responses.map(&:text))
          .to contain_exactly("Equine therapy", "Music therapy")
      end

      it "omits dismissed and promoted responses" do
        create(:other_response, :dismissed, owner: person, kind: "sector", text: "Hidden")
        create(:other_response, :promoted, owner: person, kind: "sector", text: "Promoted")

        expect(person.other_sector_responses).to be_empty
      end
    end
  end
end

RSpec.describe Person, "scholarship index helpers" do
  let(:person) { create(:person) }

  describe "#program_organization" do
    it "returns the organization on the recipient's facilitator affiliation" do
      org = create(:organization, name: "Prevail")
      create(:affiliation, person: person, organization: org, type: "facilitator")

      expect(person.program_organization).to eq(org)
    end

    it "prefers an active facilitator affiliation over a lapsed one" do
      lapsed_org = create(:organization, name: "Old Program")
      active_org = create(:organization, name: "Current Program")
      create(:affiliation, person: person, organization: lapsed_org, type: "facilitator", end_date: 1.year.ago.to_date)
      create(:affiliation, person: person, organization: active_org, type: "facilitator")

      expect(person.program_organization).to eq(active_org)
    end

    it "ignores non-facilitator affiliations" do
      create(:affiliation, person: person, organization: create(:organization), title: "Board Member")

      expect(person.program_organization).to be_nil
    end
  end

  describe "#completed_facilitator_trainings" do
    it "returns only attended facilitator-training events" do
      training = create(:event, title: "TAC251", facilitator_training: true)
      other_training = create(:event, title: "TAC252", facilitator_training: true)
      non_training = create(:event, title: "Webinar", facilitator_training: false)
      create(:event_registration, registrant: person, event: training, status: "attended")
      create(:event_registration, registrant: person, event: other_training, status: "registered")
      create(:event_registration, registrant: person, event: non_training, status: "attended")

      expect(person.completed_facilitator_trainings).to contain_exactly(training)
    end
  end

  describe "#communications_scope" do
    it "includes communications to any of the person's addresses (login, email, email_2)" do
      person = create(:person, email: "primary@example.com", email_2: "secondary@example.com")
      to_login = create(:notification, recipient_email: person.user.email)
      to_primary = create(:notification, recipient_email: "primary@example.com")
      to_secondary = create(:notification, recipient_email: "secondary@example.com")
      create(:notification, recipient_email: "unrelated@example.com")

      expect(person.communications_scope).to contain_exactly(to_login, to_primary, to_secondary)
    end

    it "still includes a communication after the person changes their email" do
      person = create(:person, user: nil, email: "old@example.com", email_2: nil)
      notification = create(:notification, recipient_email: "old@example.com")
      expect(notification.person).to eq(person)

      person.update!(email: "new@example.com")

      expect(person.reload.communications_scope).to include(notification)
    end

    it "returns none when the person has no addresses on file" do
      person = create(:person, user: nil, email: "legacy@example.com", email_2: nil)
      person.update_column(:email, nil)
      create(:notification, recipient_email: "someone@example.com")

      expect(person.communications_scope).to be_empty
    end
  end

  describe ".external_payer" do
    it "is the person chosen in settings" do
      chosen = create(:person)
      Setting.create!(external_payer_person: chosen)

      expect(described_class.external_payer).to eq(chosen)
    end

    it "falls back to the person named External Payer" do
      named = create(:person, first_name: "External", last_name: "Payer")

      expect(described_class.external_payer).to eq(named)
    end

    it "creates the person named External Payer when none exists, then reuses it" do
      payer = described_class.external_payer

      expect(described_class.external_payer).to eq(payer)
      expect(payer).to have_attributes(first_name: "External", last_name: "Payer")
    end
  end

  describe "External Payer locks" do
    let(:payer) { create(:person, first_name: "External", last_name: "Payer") }

    before { Setting.create!(external_payer_person: payer) }

    it "is the External Payer only while chosen in settings" do
      expect(payer).to be_external_payer
      expect(create(:person)).not_to be_external_payer
    end

    it "can't be renamed" do
      expect(payer.update(first_name: "Jane")).to be(false)
      expect(payer.errors[:base]).to include(a_string_including("can't be renamed"))
    end

    it "still saves other changes" do
      expect(payer.update(notes: "Holds unmatched Stripe payments")).to be(true)
    end

    it "can't be deleted" do
      expect(payer.destroy).to be(false)
      expect(payer.errors[:base]).to include(a_string_including("can't be deleted"))
      expect(described_class.exists?(payer.id)).to be(true)
    end

    it "leaves other people's renames alone" do
      person = create(:person)

      expect(person.update(first_name: "Renamed")).to be(true)
    end
  end

  describe "shared record locks" do
    let(:shared) { create(:person, first_name: "AWBW", last_name: "Programs") }

    before { Setting.create!(programs_person: shared) }

    it "says why while chosen in settings" do
      expect(shared.lock_reason).to eq("it's chosen in App settings")
      expect(create(:person).lock_reason).to be_nil
    end

    it "can't be renamed" do
      expect(shared.update(last_name: "Staff")).to be(false)
      expect(shared.errors[:base]).to include("The AWBW Programs record can't be renamed — it's chosen in App settings.")
    end

    it "can't be deleted" do
      expect(shared.destroy).to be(false)
      expect(described_class.exists?(shared.id)).to be(true)
    end

    it "unlocks once no longer chosen" do
      Setting.current.update!(programs_person: nil)

      expect(shared.reload.update(last_name: "Staff")).to be(true)
    end

    it "locks the CE administrator and participant stand-in too" do
      administrator, stand_in = create_list(:person, 2)
      Setting.current.update!(ce_administrator: administrator, participant_credit_person: stand_in)

      expect(administrator.reload.update(last_name: "Renamed")).to be(false)
      expect(stand_in.reload.destroy).to be(false)
    end
  end

  describe "FileMaker codes" do
    it "parses a trimmed, de-duplicated list from the column" do
      person = build(:person, filemaker_code: " 00006 , 00012,00006 ")

      expect(person.filemaker_codes).to eq(%w[00006 00012])
    end

    it "is empty when the column is blank" do
      expect(build(:person, filemaker_code: nil).filemaker_codes).to eq([])
    end

    it "combines mixed strings and lists into one sorted normalized value" do
      expect(Person.join_filemaker_codes("00012, 00006", " 00031 ", nil, "00006")).to eq("00006, 00012, 00031")
    end

    it "returns nil when there is nothing to combine" do
      expect(Person.join_filemaker_codes(nil, "")).to be_nil
    end
  end

  describe ".find_by_any_email" do
    it "matches on email, email_2, or the login email, case-insensitively" do
      by_primary = create(:person, user: nil, email: "primary@example.com", email_2: nil)
      by_secondary = create(:person, user: nil, email: "p2@example.com", email_2: "secondary@example.com")
      by_login = create(:person)

      expect(Person.find_by_any_email("PRIMARY@example.com")).to eq(by_primary)
      expect(Person.find_by_any_email("secondary@example.com")).to eq(by_secondary)
      expect(Person.find_by_any_email(by_login.user.email.upcase)).to eq(by_login)
    end

    it "returns nil for a blank or unknown address" do
      create(:person, user: nil, email: "known@example.com", email_2: nil)

      expect(Person.find_by_any_email("")).to be_nil
      expect(Person.find_by_any_email(nil)).to be_nil
      expect(Person.find_by_any_email("nobody@example.com")).to be_nil
    end
  end
end

RSpec.describe Person, "#current_membership" do
  let(:person) { create(:person) }

  it "prefers the active membership over a newer renewal-off one" do
    live = create(:membership, person: person)
    create(:membership, :renewal_off, person: person,
      start_date: Date.current + 2.years, end_date: Date.current + 3.years)

    expect(person.current_membership).to eq(live)
  end

  it "returns the active membership" do
    active = create(:membership, person: person)

    expect(person.current_membership).to eq(active)
  end

  it "falls back to the soonest upcoming membership" do
    create(:membership, :renewal_off, person: person,
      start_date: Date.current + 2.years, end_date: Date.current + 3.years)
    sooner = create(:membership, person: person,
      start_date: Date.current + 1.month, end_date: Date.current + 1.year)

    expect(person.current_membership).to eq(sooner)
  end

  it "treats a membership whose term starts in the future as upcoming" do
    create(:membership, :renewal_off, person: person,
      start_date: Date.current + 2.years, end_date: Date.current + 3.years)
    billed = create(:membership, person: person,
      start_date: Date.current + 1.month, end_date: Date.current + 1.year - 1.day)

    expect(person.current_membership).to eq(billed)
  end

  it "falls back to the most recent membership when all have ended" do
    create(:membership, :renewal_off, person: person,
      start_date: Date.current - 3.years, end_date: Date.current - 2.years)
    newer = create(:membership, :renewal_off, person: person,
      start_date: Date.current - 1.year, end_date: Date.current - 1.day)

    expect(person.current_membership).to eq(newer)
  end

  it "returns nil when the person has no membership" do
    expect(person.current_membership).to be_nil
  end
end

RSpec.describe Person, "#paid_member?" do
  let(:person) { create(:person) }

  it "is true for an active membership with a comped invoice" do
    membership = create(:membership, person: person)
    create(:membership_invoice, :comped, membership: membership)

    expect(person.paid_member?).to be(true)
  end

  it "is true when current invoices are covered by allocations" do
    membership = create(:membership, person: person)
    invoice = create(:membership_invoice, membership: membership)
    payment = create(:payment, person: person,
      amount_cents: invoice.cost_cents, amount_cents_remaining: invoice.cost_cents)

    create(:allocation, source: payment, allocatable: invoice, amount: invoice.cost_cents)

    expect(person.paid_member?).to be(true)
  end

  it "is true when renewal is off" do
    membership = create(:membership, :renewal_off, person: person)
    create(:membership_invoice, :comped, membership: membership)

    expect(person.paid_member?).to be(true)
  end

  it "is false when a current invoice is unpaid" do
    membership = create(:membership, person: person)
    create(:membership_invoice, membership: membership)

    expect(person.paid_member?).to be(false)
  end

  it "is false for a locked membership" do
    membership = create(:membership, person: person, locked_at: Time.current)
    create(:membership_invoice, :comped, membership: membership)

    expect(person.paid_member?).to be(false)
  end

  it "is false before the term starts" do
    membership = create(:membership, person: person,
      start_date: Date.current + 1.month, end_date: Date.current + 1.year)
    create(:membership_invoice, :comped, membership: membership,
      start_date: membership.start_date, end_date: membership.end_date)

    expect(person.paid_member?).to be(false)
  end

  it "is false after the term ends" do
    membership = create(:membership, person: person,
      start_date: Date.current - 1.year, end_date: Date.current - 1.day)
    create(:membership_invoice, :comped, membership: membership,
      start_date: membership.start_date, end_date: membership.end_date)

    expect(person.paid_member?).to be(false)
  end

  it "ignores a future invoice" do
    membership = create(:membership, person: person,
      start_date: Date.current, end_date: Date.current + 2.months)
    create(:membership_invoice, :comped, membership: membership,
      start_date: Date.current, end_date: Date.current + 1.month - 1.day)
    create(:membership_invoice, membership: membership,
      start_date: Date.current + 1.month, end_date: Date.current + 2.months)

    expect(person.paid_member?).to be(true)
  end
end

RSpec.describe Person, "#stripe_customer" do
  let(:person) { create(:person) }

  it "returns the default Stripe customer" do
    stripe = Pay::Stripe::Customer.create!(owner: person, processor: "stripe",
      processor_id: "cus_stripe", default: true)
    create(:pay_customer, owner: person, processor: "braintree",
      processor_id: "cus_braintree", default: false)

    expect(person.stripe_customer).to eq(stripe)
  end

  it "reuses the default Stripe customer for membership billing" do
    stripe = Pay::Stripe::Customer.create!(owner: person, processor: "stripe",
      processor_id: "cus_stripe", default: true)

    expect(person.stripe_payment_processor).to eq(stripe)
  end

  it "creates a Stripe processor only when no Stripe default exists" do
    expect { person.stripe_payment_processor }.to change(Pay::Customer, :count).by(1)
    expect(person.stripe_payment_processor.processor).to eq("stripe")
  end
end
