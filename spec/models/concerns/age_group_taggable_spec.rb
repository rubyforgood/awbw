require "rails_helper"

# Person is used as the host model; the concern is also mixed into Organization
# and exercised there via the aggregation specs.
RSpec.describe AgeGroupTaggable do
  let(:age_type) { create(:category_type, name: "AgeRange", published: true) }
  let!(:young) { create(:category, :published, category_type: age_type, name: "3-5") }
  let!(:teen) { create(:category, :published, category_type: age_type, name: "13-17") }
  let!(:adult) { create(:category, :published, category_type: age_type, name: "18+") }
  # A non-age category to prove the concern leaves other taggings alone.
  let(:setting_type) { create(:category_type, name: "WorkshopEnvironment", published: true) }
  let!(:clinical) { create(:category, :published, category_type: setting_type, name: "Clinical setting") }

  let(:person) { create(:person) }

  describe "#tag_age_groups" do
    it "keeps one row when a concurrent submission tags the same age group first" do
      person.categorizable_items.create!(category: young, is_primary: false)
      allow(person.categorizable_items).to receive(:find_or_initialize_by) { |attrs| person.categorizable_items.build(attrs) }
      allow_any_instance_of(ActiveRecord::Validations::UniquenessValidator).to receive(:validate_each)

      person.tag_age_groups(primary_ids: [ young.id ], additional_ids: [])

      expect(person.categorizable_items.where(category: young).pluck(:is_primary)).to eq([ true ])
    end

    it "tags primary and additional age groups with the right is_primary flag" do
      person.tag_age_groups(primary_ids: [ young.id ], additional_ids: [ teen.id, adult.id ])

      expect(person.primary_age_groups).to contain_exactly(young)
      expect(person.additional_age_groups).to contain_exactly(teen, adult)
    end

    it "treats a category named in both lists as primary" do
      person.tag_age_groups(primary_ids: [ young.id ], additional_ids: [ young.id, teen.id ])

      expect(person.primary_age_groups).to contain_exactly(young)
      expect(person.additional_age_groups).to contain_exactly(teen)
    end

    it "is additive — it preserves age groups and other categories tagged earlier" do
      person.categories << clinical
      person.tag_age_groups(primary_ids: [ young.id ], additional_ids: [])
      person.tag_age_groups(primary_ids: [], additional_ids: [ teen.id ])

      expect(person.primary_age_groups).to contain_exactly(young)
      expect(person.additional_age_groups).to contain_exactly(teen)
      expect(person.categories).to include(clinical)
    end

    it "reassigns the primary but keeps other age groups when given only a primary" do
      person.tag_age_groups(primary_ids: [ teen.id ], additional_ids: [])

      person.tag_age_groups(primary_ids: [ young.id ], additional_ids: [])

      expect(person.primary_age_groups).to contain_exactly(young)
      expect(person.additional_age_groups).to contain_exactly(teen)
    end

    it "with replace: true, drops age groups not in the submitted set but leaves non-age categories" do
      person.categories << clinical
      person.tag_age_groups(primary_ids: [ adult.id ], additional_ids: [])

      person.tag_age_groups(primary_ids: [ young.id ], additional_ids: [ teen.id ], replace: true)

      expect(person.primary_age_groups).to contain_exactly(young)
      expect(person.additional_age_groups).to contain_exactly(teen)
      expect(person.categories).to include(clinical)
    end
  end
end
