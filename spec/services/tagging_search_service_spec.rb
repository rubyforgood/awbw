require "rails_helper"

RSpec.describe TaggingSearchService do
  let!(:user) { create(:user, :member) }
  let!(:sector) { create(:sector, :published, name: "Youth") }
  let!(:category_type) { create(:category_type, name: "Theme") }
  let!(:category) { create(:category, :published, name: "Healing", category_type: category_type) }

  let!(:workshop) { create(:workshop, :published, title: "Art for Healing") }

  before do
    create(:sectorable_item, sector: sector, sectorable: workshop)
    create(:categorizable_item, category: category, categorizable: workshop)
  end

  describe "#call" do
    context "when no filters are provided" do
      it "returns empty paginated collections for all types" do
        results = described_class.new(user: user).call(
          sector_names_all: nil,
          category_names_all: nil,
          pages: {},
          number_of_items_per_page: 9
        )

        expect(results).to be_a(Hash)

        results.each do |_type, collection|
          expect(collection).to respond_to(:total_entries)
          expect(collection.total_entries).to eq(0)
          expect(collection).to be_empty
        end
      end
    end

    context "when no sector_names_all or category_names_all are provided" do
      it "returns empty results for all taggable models" do
        result = described_class.new(user: user).call(
          sector_names_all: nil,
          category_names_all: nil
        )

        expect(result).to be_a(Hash)
        expect(result.keys).to match_array(Tag::TAGGABLE_META.keys)

        result.each do |_, collection|
          expect(collection).to eq([])
        end
      end
    end

    context "when filtering by sector" do
      it "returns matching tagged content" do
        results = described_class.new(user: user).call(
          sector_names_all: "Youth",
          category_names_all: nil,
          pages: {},
          number_of_items_per_page: 9
        )

        expect(results[:workshops].map(&:title)).to include("Art for Healing")
      end
    end

    context "when filtering by category" do
      it "returns matching tagged content" do
        results = described_class.new(user: user).call(
          sector_names_all: nil,
          category_names_all: "Healing",
          pages: {},
          number_of_items_per_page: 9
        )

        expect(results[:workshops].map(&:title)).to include("Art for Healing")
      end
    end

    context "when filters do not match anything" do
      it "returns empty collections" do
        results = described_class.new(user: user).call(
          sector_names_all: "Nonexistent",
          category_names_all: nil,
          pages: {},
          number_of_items_per_page: 9
        )

        expect(results[:workshops]).to be_empty
        expect(results[:workshops].total_entries).to eq(0)
      end

      it "returns empty collections for partial/substring matches" do
        # Should NOT match "Youth" sector with partial search "You"
        results = described_class.new(user: user).call(
          sector_names_all: "You",
          category_names_all: nil,
          pages: {},
          number_of_items_per_page: 9
        )

        expect(results[:workshops]).to be_empty

        # Should NOT match "Healing" category with partial search "Heal"
        results = described_class.new(user: user).call(
          sector_names_all: nil,
          category_names_all: "Heal",
          pages: {},
          number_of_items_per_page: 9
        )

        expect(results[:workshops]).to be_empty
      end
    end

    context "with grants (admin-only)" do
      let!(:admin) { create(:user, :admin) }
      let!(:grant) { create(:grant, name: "Youth Fund", sectors: [ sector ]) }

      it "returns matching grants for an admin" do
        results = described_class.new(user: admin).call(
          sector_names_all: "Youth",
          category_names_all: nil,
          pages: {},
          number_of_items_per_page: 9
        )

        expect(results[:grants].map(&:name)).to include("Youth Fund")
      end

      it "hides grants from non-admins" do
        results = described_class.new(user: user).call(
          sector_names_all: "Youth",
          category_names_all: nil,
          pages: {},
          number_of_items_per_page: 9
        )

        expect(results[:grants]).to be_empty
      end
    end

    context "with people (People-index-only)" do
      let!(:admin) { create(:user, :admin) }
      let!(:person) { create(:person, first_name: "Tagged", last_name: "Facilitator") }

      before { create(:sectorable_item, sector: sector, sectorable: person) }

      it "returns matching people for a viewer allowed to see the People index" do
        results = described_class.new(user: admin).call(
          sector_names_all: "Youth", category_names_all: nil, pages: {}, number_of_items_per_page: 9
        )

        expect(results[:people].map(&:title)).to include("Tagged Facilitator")
      end

      it "hides people from viewers who cannot see the People index" do
        results = described_class.new(user: user).call(
          sector_names_all: "Youth", category_names_all: nil, pages: {}, number_of_items_per_page: 9
        )

        expect(results[:people]).to be_empty
      end

      it "hides people from guests" do
        results = described_class.new(user: nil).call(
          sector_names_all: "Youth", category_names_all: nil, pages: {}, number_of_items_per_page: 9
        )

        expect(results[:people]).to be_empty
      end
    end

    context "with organizations (Organizations-index-only)" do
      let!(:admin) { create(:user, :admin) }
      let!(:organization) { create(:organization, name: "Tagged Org") }

      before do
        person = create(:person)
        create(:sectorable_item, sector: sector, sectorable: person, is_primary: true)
        create(:affiliation, :facilitator, organization: organization, person: person)
      end

      it "returns organizations whose active facilitators hold the sector, with their totals" do
        own_only = create(:organization, name: "Own Tag Org")
        create(:sectorable_item, sector: sector, sectorable: own_only)
        former_only = create(:organization, name: "Former Org")
        former = create(:person)
        create(:sectorable_item, sector: sector, sectorable: former, is_primary: true)
        create(:affiliation, :facilitator, organization: former_only, person: former, end_date: 1.year.ago)

        results = described_class.new(user: admin).call(
          sector_names_all: "Youth", category_names_all: nil, pages: {}, number_of_items_per_page: 9
        )

        expect(results[:organizations].map(&:title)).to contain_exactly("Tagged Org")
        row = results[:organizations].first.tag_search_totals("Youth").sole
        expect([ row.tag, row.total, row.primary_count ]).to eq([ sector, 1, 1 ])
      end

      it "hides organizations from non-admins in production" do
        allow(Rails.env).to receive(:production?).and_return(true)
        results = described_class.new(user: user).call(
          sector_names_all: "Youth", category_names_all: nil, pages: {}, number_of_items_per_page: 9
        )

        expect(results[:organizations]).to be_empty
      end

      it "hides organizations from guests" do
        results = described_class.new(user: nil).call(
          sector_names_all: "Youth", category_names_all: nil, pages: {}, number_of_items_per_page: 9
        )

        expect(results[:organizations]).to be_empty
      end
    end

    context "as a guest (nil user)" do
      it "returns only publicly visible results" do
        results = described_class.new(user: nil).call(
          sector_names_all: "Youth",
          category_names_all: nil,
          pages: {},
          number_of_items_per_page: 9
        )

        expect(results).to be_a(Hash)
        expect(results.keys).to match_array(Tag::TAGGABLE_META.keys)
      end
    end
  end
end
