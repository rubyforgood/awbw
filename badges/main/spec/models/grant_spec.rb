require "rails_helper"

RSpec.describe Grant, type: :model do
  describe "associations" do
    it { is_expected.to belong_to(:funder).optional }
    it { is_expected.to belong_to(:created_by).class_name("User").optional }
    it { is_expected.to belong_to(:updated_by).class_name("User").optional }
    it { is_expected.to have_many(:grant_periods).dependent(:destroy) }
    it { is_expected.to have_many(:scholarships).through(:grant_periods) }
    it { is_expected.to have_many(:sectorable_items).dependent(:destroy) }
    it { is_expected.to have_many(:sectors).through(:sectorable_items) }
    it { is_expected.to have_many(:categorizable_items).dependent(:destroy) }
    it { is_expected.to have_many(:categories).through(:categorizable_items) }
  end

  describe "tagging" do
    let(:sector) { create(:sector) }
    let(:category) { create(:category) }

    it "attaches sectors and categories assigned by id on a new record" do
      grant = create(:grant, sector_ids: [ sector.id ], category_ids: [ category.id ])

      expect(grant.reload.sectors).to contain_exactly(sector)
      expect(grant.categories).to contain_exactly(category)
    end

    it "updates sectors and categories by id on an existing record" do
      grant = create(:grant, sectors: [ sector ])
      other_sector = create(:sector)

      grant.update!(sector_ids: [ other_sector.id ], category_ids: [ category.id ])

      expect(grant.reload.sectors).to contain_exactly(other_sector)
      expect(grant.categories).to contain_exactly(category)
    end

    describe ".sector_names_all / .category_names_all" do
      it "finds grants carrying the given tags" do
        tagged = create(:grant, sectors: [ sector ], categories: [ category ])
        create(:grant)

        expect(Grant.sector_names_all(sector.name)).to contain_exactly(tagged)
        expect(Grant.category_names_all(category.name)).to contain_exactly(tagged)
      end
    end

    it "responds to a no-op published scope covering every grant" do
      grant = create(:grant)
      expect(Grant.published).to include(grant)
    end
  end

  describe "planned_giving" do
    it "defaults to false" do
      expect(Grant.new.planned_giving).to be(false)
    end
  end

  describe "in_memoriam" do
    it "defaults to false" do
      expect(Grant.new.in_memoriam).to be(false)
    end
  end

  describe "validations" do
    it { is_expected.to validate_presence_of(:name) }

    it "rejects a second grant with the same name from the same funder" do
      grant = create(:grant, name: "Annual Fund")
      duplicate = build(:grant, name: "annual fund", funder: grant.funder)
      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:name]).to include("is already used for this funder")
      expect(build(:grant, name: "Annual Fund")).to be_valid
    end

    it "is valid with an organization funder" do
      expect(build(:grant)).to be_valid
    end

    it "is valid with a person funder" do
      expect(build(:grant, :donated_by_person)).to be_valid
    end

    it "attaches the missing-funder error to funder_sgid so the form field shows it" do
      grant = build(:grant, funder: nil)

      expect(grant).not_to be_valid
      expect(grant.errors[:funder_sgid]).to include("must be selected")
      expect(grant.errors.full_messages).to include("Funder must be selected")
    end
  end

  describe "#funder_sgid" do
    it "round-trips a funder through a signed global id" do
      organization = create(:organization)
      grant = build(:grant)
      grant.funder_sgid = organization.to_signed_global_id.to_s
      expect(grant.funder).to eq(organization)
      expect(GlobalID::Locator.locate_signed(grant.funder_sgid)).to eq(organization)
    end
  end

  describe "#funder_name" do
    it "uses the linked funder's name when no display name is set" do
      organization = create(:organization, name: "Acme Foundation")
      expect(build(:grant, funder: organization).funder_name).to eq("Acme Foundation")
    end

    it "prefers the funder display name when present" do
      person = create(:person, first_name: "Jane", last_name: "Doe")
      grant = build(:grant, funder: person, funder_display_name: "The Doe Family Fund")
      expect(grant.funder_name).to eq("The Doe Family Fund")
    end
  end

  describe "list accessors" do
    let(:grant) { build(:grant, eligibility_criteria: "One\n\n  Two  \n", tasks: "A\nB") }

    it "splits eligibility criteria into a trimmed list" do
      expect(grant.eligibility_criteria_list).to eq([ "One", "Two" ])
    end

    it "splits tasks into a list" do
      expect(grant.task_list).to eq([ "A", "B" ])
    end
  end

  describe "#name_with_funder" do
    it "appends the funder name in parens" do
      organization = build(:organization, name: "Acme Foundation")
      grant = build(:grant, name: "Spring Fund", funder: organization)
      expect(grant.name_with_funder).to eq("Spring Fund (Acme Foundation)")
    end

    it "falls back to the bare name when there is no funder" do
      grant = build(:grant, name: "Spring Fund")
      allow(grant).to receive(:funder_name).and_return(nil)
      expect(grant.name_with_funder).to eq("Spring Fund")
    end
  end

  describe "periods" do
    let(:grant) { create(:grant, amount_cents: 100_000, funds_received_on: Date.new(2025, 1, 5)) }
    let!(:newer) { create(:grant_period, grant:, amount_cents: 50_000, funds_received_on: Date.new(2026, 1, 5)) }

    it "lists the newest period first" do
      expect(grant.reload.grant_periods.map(&:year)).to eq([ 2026, 2025 ])
    end

    it "totals money across its periods" do
      create(:scholarship, grant_period: newer, amount_cents: 20_000)
      expect(grant.reload.amount_cents).to eq(150_000)
      expect(grant.scholarships_total_cents).to eq(20_000)
      expect(grant.remaining_cents).to eq(130_000)
    end

    it "treats the latest period with funds left as current" do
      create(:scholarship, grant_period: newer, amount_cents: 50_000)
      expect(grant.reload.current_period.year).to eq(2025)
    end

    it "builds a first period for a new grant" do
      new_grant = Grant.new
      expect(new_grant.build_first_period).to be_new_record
      expect(new_grant.build_first_period).to equal(new_grant.grant_periods.first)
    end
  end

  describe ".for_report" do
    let(:funder) { create(:organization) }
    let!(:grant) { create(:grant, funder:) }
    let!(:other) { create(:grant, name: "Other", funder:) }

    it "is nil when neither filter is set" do
      expect(Grant.for_report).to be_nil
    end

    it "narrows to one grant, or to the funder's grants" do
      expect(Grant.for_report(grant:)).to contain_exactly(grant)
      expect(Grant.for_report(funder:)).to contain_exactly(grant, other)
    end
  end

  describe "destroying" do
    it "keeps a grant whose periods have scholarships" do
      grant = create(:grant)
      create(:scholarship, grant:)
      expect(grant.destroy).to be(false)
      expect(grant.errors[:base]).to include("Can't delete a grant that has scholarships awarded from it")
    end

    it "removes a grant and its empty periods" do
      grant = create(:grant)
      expect { grant.destroy }.to change(GrantPeriod, :count).by(-1)
    end
  end

  describe "budget helpers" do
    let(:grant) { create(:grant, amount_cents: 100_000) }

    it "sums awarded scholarships" do
      create(:scholarship, grant:, amount_cents: 30_000)
      create(:scholarship, grant:, amount_cents: 20_000)
      expect(grant.scholarships_total_cents).to eq(50_000)
    end

    it "sums the preloaded association without an extra query" do
      create(:scholarship, grant:, amount_cents: 30_000)
      create(:scholarship, grant:, amount_cents: 20_000)
      preloaded = Grant.includes(grant_periods: :scholarships).find(grant.id)

      queries = []
      subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
        queries << payload[:sql] unless payload[:name] == "SCHEMA"
      end
      total = preloaded.scholarships_total_cents
      ActiveSupport::Notifications.unsubscribe(subscriber)

      expect(total).to eq(50_000)
      expect(queries).to be_empty
    end

    it "reports remaining funds" do
      create(:scholarship, grant:, amount_cents: 40_000)
      expect(grant.remaining_cents).to eq(60_000)
    end

    it "excludes declined scholarships from the total and frees their funds" do
      create(:scholarship, grant:, amount_cents: 30_000)
      declined = create(:scholarship, grant:, amount_cents: 20_000)
      declined.decline_agreement!("Not this year")

      expect(grant.scholarships_total_cents).to eq(30_000)
      expect(grant.remaining_cents).to eq(70_000)
    end

    it "excludes declined scholarships from the preloaded (in-memory) total too" do
      create(:scholarship, grant:, amount_cents: 30_000)
      create(:scholarship, grant:, amount_cents: 20_000).decline_agreement!("out")
      preloaded = Grant.includes(grant_periods: :scholarships).find(grant.id)

      expect(preloaded.scholarships_total_cents).to eq(30_000)
    end
  end

  describe ".with_funds_remaining" do
    it "includes grants with unallocated funds and excludes fully-allocated ones" do
      has_funds = create(:grant, amount_cents: 100_000)
      create(:scholarship, grant: has_funds, amount_cents: 40_000)
      untouched = create(:grant, amount_cents: 50_000)
      exhausted = create(:grant, amount_cents: 30_000)
      create(:scholarship, grant: exhausted, amount_cents: 30_000)

      expect(Grant.with_funds_remaining).to contain_exactly(has_funds, untouched)
    end
  end

  describe ".fully_issued" do
    it "includes fully-allocated grants and excludes ones with funds left" do
      has_funds = create(:grant, amount_cents: 100_000)
      create(:scholarship, grant: has_funds, amount_cents: 40_000)
      exhausted = create(:grant, amount_cents: 30_000)
      create(:scholarship, grant: exhausted, amount_cents: 30_000)

      expect(Grant.fully_issued).to contain_exactly(exhausted)
    end
  end

  describe "task-completion scopes" do
    it "separates all-completed grants from those with outstanding tasks" do
      all_done = create(:grant)
      create(:scholarship, grant: all_done, tasks_completed: true)
      mixed = create(:grant)
      create(:scholarship, grant: mixed, tasks_completed: true)
      create(:scholarship, grant: mixed, tasks_completed: false)
      no_scholarships = create(:grant)

      expect(Grant.all_tasks_completed).to contain_exactly(all_done)
      expect(Grant.tasks_outstanding).to contain_exactly(mixed)
      expect(Grant.all_tasks_completed).not_to include(no_scholarships)
    end

    it "ignores grant-less scholarships when computing completion" do
      # A grant-less, incomplete scholarship has a NULL grant_period_id.
      create(:scholarship, grant: nil, tasks_completed: false)
      all_done = create(:grant)
      create(:scholarship, grant: all_done, tasks_completed: true)

      expect(Grant.all_tasks_completed).to contain_exactly(all_done)
    end
  end

  describe "#communications_email" do
    it "uses an organization funder's email" do
      org = create(:organization, email: "grants@acme.org")
      grant = create(:grant, funder: org)

      expect(grant.communications_email).to eq("grants@acme.org")
    end

    it "uses a person funder's preferred email" do
      person = create(:person)
      grant = create(:grant, :donated_by_person, funder: person)

      expect(grant.communications_email).to eq(person.preferred_email)
    end
  end
end
