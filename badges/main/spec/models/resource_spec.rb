require 'rails_helper'

RSpec.describe Resource do
  it_behaves_like "featureable", factory: :resource
  it_behaves_like "author_creditable", factory: :resource, org_credited: true

  it { should have_many(:reports) } # As owner

  describe 'associations' do
    it { should belong_to(:author).class_name("Person").optional }
    it { should belong_to(:organization).optional }

    # Nested Attributes
    it { should accept_nested_attributes_for(:primary_asset).allow_destroy(true) }
    it { should accept_nested_attributes_for(:gallery_assets).allow_destroy(true) }
  end

  describe "#author_person" do
    let(:creator) { create(:user, :with_person) }
    let(:facilitator) { create(:person) }

    it "returns the explicitly chosen author when present" do
      resource = create(:resource, created_by: creator, author: facilitator)
      expect(resource.author_person).to eq(facilitator)
    end

    it "falls back to the creating user's person when no author is set" do
      resource = create(:resource, created_by: creator, author: nil)
      expect(resource.author_person).to eq(creator.person)
    end

    it "credits the author over the creator via author_credit" do
      resource = create(:resource, created_by: creator, author: facilitator,
                                   author_credit_preference: "full_name")
      expect(resource.author_credit).to eq(facilitator.full_name)
    end
  end

  describe "#author_credit with a legacy free-text name" do
    let(:creator) { create(:user, :with_person) }

    it "uses the legacy name when no author is credited" do
      resource = create(:resource, created_by: creator, author: nil, legacy_author_name: "Jane Legacy")
      expect(resource.author_credit).to eq("Jane Legacy")
    end

    it "is suppressed rather than exposing the legacy name" do
      resource = create(:resource, created_by: creator, author: nil, legacy_author_name: "Jane Legacy",
                                   author_credit_preference: "anonymous")
      expect(resource.author_credit).to eq("AWBW Staff")
    end
  end

  describe "#kind_options" do
    it "offers only the published kinds for a new record" do
      expect(Resource.new.kind_options).to eq(Resource::PUBLISHED_KINDS)
    end

    it "keeps an unsearchable kind the record already has" do
      expect(Resource.new(kind: "Story").kind_options).to eq(Resource::PUBLISHED_KINDS + [ "Story" ])
    end

    it "leaves out other unsearchable kinds" do
      expect(Resource.new(kind: "Story").kind_options).not_to include("Resource", "Theme")
    end

    it "offers every kind when asked for all" do
      expect(Resource.new(kind: "Handout").kind_options(all: true)).to eq(Resource::KINDS)
    end
  end

  describe ".sorted_by" do
    # update_columns after create: the factory's after(:create) sector touches updated_at
    let!(:older) { create(:resource, title: "Bravo", kind: "Toolkit", created_at: 2.days.ago).tap { |r| r.update_columns(updated_at: 1.hour.ago) } }
    let!(:newer) { create(:resource, title: "Alpha", kind: "Handout", created_at: 1.day.ago).tap { |r| r.update_columns(updated_at: 2.hours.ago) } }

    it "sorts by created, modified, title, and kind" do
      expect(Resource.sorted_by("created")).to eq([ newer, older ])
      expect(Resource.sorted_by("modified")).to eq([ older, newer ])
      expect(Resource.sorted_by("title")).to eq([ newer, older ])
      expect(Resource.sorted_by("kind")).to eq([ newer, older ])
    end

    it "falls back to featured first" do
      older.update!(featured: true)
      expect(Resource.sorted_by(nil)).to eq([ older, newer ])
    end
  end

  describe 'validations' do
    # Requires associations for create
    it { should validate_presence_of(:title) }
    it { should validate_presence_of(:kind) }
  end

  it 'is valid with valid attributes' do
    # Note: Factory needs associations uncommented for create
    # expect(build(:resource)).to be_valid
  end

  # SearchCop
  describe 'search' do
    it 'returns correct resources when searching for the same random string' do
      random_string = Array.new(3) { SecureRandom.alphanumeric(6) }.join(' ')
      user = create(:user)

      resource1 = Resource.create!(title: random_string, created_by: user, kind: "Handout")
      resource2 = Resource.create!(title: "Other", created_by: user, kind: "Handout")

      expect(Resource.count).to eq(2)

      results = Resource.search(random_string)
      expect(results).to contain_exactly(resource1)
    end

    describe "the legacy author name" do
      let(:creator) { create(:user) }

      it "still finds a resource credited by its legacy name" do
        resource = create(:resource, created_by: creator, author: nil, legacy_author_name: "Jane Legacy")

        expect(Resource.search_by_params(query: "Jane Legacy")).to include(resource)
      end

      it "does not find a resource whose legacy name is suppressed as anonymous" do
        resource = create(:resource, created_by: creator, author: nil, legacy_author_name: "Jane Legacy",
                                     author_credit_preference: "anonymous")

        expect(resource.author_credit).to eq(AuthorCreditable::ORG_AUTHOR_LABEL)
        expect(Resource.search_by_params(query: "Jane Legacy")).not_to include(resource)
      end
    end
  end

  describe 'scopes' do
    describe '.by_featured_first' do
      it 'orders featured resources before non-featured resources' do
        user = create(:user)

        # Create resources in chronological order
        resource1 = Resource.create!(title: "Non-featured 1", created_by: user, kind: "Handout", featured: false, created_at: 3.days.ago)
        resource2 = Resource.create!(title: "Featured 1", created_by: user, kind: "Handout", featured: true, created_at: 2.days.ago)
        resource3 = Resource.create!(title: "Non-featured 2", created_by: user, kind: "Handout", featured: false, created_at: 1.day.ago)
        resource4 = Resource.create!(title: "Featured 2", created_by: user, kind: "Handout", featured: true, created_at: 1.hour.ago)

        results = Resource.by_featured_first

        # Featured resources should come first (ordered by created_at desc), then non-featured (ordered by created_at desc)
        expect(results).to eq([ resource4, resource2, resource3, resource1 ])
      end
    end
  end

  describe ".training_certificate_signatures_file" do
    it "returns nil when no matching record exists" do
      expect(Resource.training_certificate_signatures_file).to be_nil
    end

    it "returns nil when the record exists but has no attached image" do
      create(:resource, role: "training_signatures")

      expect(Resource.training_certificate_signatures_file).to be_nil
    end

    it "returns the attached file when the record has one" do
      resource = create(:resource, role: "training_signatures")
      create(:primary_asset, :with_file, owner: resource)

      file = Resource.training_certificate_signatures_file

      expect(file).to be_attached
    end
  end

  describe ".ce_certificate_signature_file" do
    it "returns nil when no matching record exists" do
      expect(Resource.ce_certificate_signature_file).to be_nil
    end

    it "returns nil when the record exists but has no attached image" do
      create(:resource, role: "ce_signatures")

      expect(Resource.ce_certificate_signature_file).to be_nil
    end

    it "returns the attached file when the record has one" do
      resource = create(:resource, role: "ce_signatures")
      create(:primary_asset, :with_file, owner: resource)

      expect(Resource.ce_certificate_signature_file).to be_attached
    end
  end

  describe ".certificate_frame_file" do
    it "returns nil when no record exists for the category" do
      expect(Resource.certificate_frame_file(:training)).to be_nil
    end

    it "returns nil for an unknown category" do
      expect(Resource.certificate_frame_file(:nonsense)).to be_nil
    end

    it "returns the attached frame for the matching category" do
      resource = create(:resource, role: "on_demand_frame")
      create(:primary_asset, :with_file, owner: resource)

      expect(Resource.certificate_frame_file(:on_demand)).to be_attached
    end

    it "matches the category by role, not across categories" do
      resource = create(:resource, role: "training_frame")
      create(:primary_asset, :with_file, owner: resource)

      expect(Resource.certificate_frame_file(:training)).to be_attached
      expect(Resource.certificate_frame_file(:other)).to be_nil
    end

    it "skips a frame whose only file isn't an image, so the built-in design shows" do
      resource = create(:resource, role: "training_frame")
      create(:downloadable_asset, owner: resource)

      expect(Resource.certificate_frame_file(:training)).to be_nil
    end
  end

  describe ".ce_certificate_frame_file" do
    it "returns nil when no record exists" do
      expect(Resource.ce_certificate_frame_file).to be_nil
    end

    it "returns the attached frame when the record has one" do
      resource = create(:resource, role: "ce_frame")
      create(:primary_asset, :with_file, owner: resource)

      expect(Resource.ce_certificate_frame_file).to be_attached
    end
  end

  describe ".for_role" do
    it "returns the resource connected to the role" do
      connected = create(:resource, title: "Any signature art", role: "training_signatures")

      expect(Resource.for_role("training_signatures")).to eq(connected)
    end

    it "falls back to the legacy title match when nothing is connected" do
      legacy = create(:resource, title: Resource::LEGACY_ROLE_TITLES["w9"])

      expect(Resource.for_role("w9")).to eq(legacy)
    end

    it "prefers the connected resource over a legacy title-matched record" do
      create(:resource, title: Resource::LEGACY_ROLE_TITLES["training_signatures"])
      connected = create(:resource, title: "Newer signature art", role: "training_signatures")

      expect(Resource.for_role("training_signatures")).to eq(connected)
    end

    it "returns nil when neither exists" do
      expect(Resource.for_role("w9")).to be_nil
    end
  end

  describe ".for_roles" do
    it "returns the filled roles in the given order, skipping empty ones" do
      letter = create(:resource, role: "supervisor_letter")
      handouts = create(:resource, role: "training_handouts")

      expect(Resource.for_roles(Resource::HANDOUT_ROLES)).to eq([ handouts, letter ])
    end
  end

  describe "#effective_role" do
    it "is the connected role" do
      expect(build(:resource, role: "w9").effective_role).to eq("w9")
    end

    it "is the role a legacy title stands for, ignoring case" do
      expect(build(:resource, title: "AHA Moments").effective_role).to eq("aha_moments")
    end

    it "is nil for an ordinary resource" do
      expect(build(:resource, title: "Some handout").effective_role).to be_nil
    end
  end

  describe "role" do
    it "rejects a role outside the known set" do
      resource = build(:resource, role: "bogus")

      expect(resource).not_to be_valid
      expect(resource.errors[:role]).to be_present
    end

    it "normalizes a blank role to nil (not connected)" do
      resource = create(:resource, role: "")

      expect(resource.role).to be_nil
    end

    it "forbids two resources sharing a role" do
      create(:resource, role: "ce_frame")

      expect { create(:resource, role: "ce_frame") }.to raise_error(ActiveRecord::RecordNotUnique)
    end
  end

  describe "#connected_workshops" do
    let(:resource) { create(:resource) }
    let(:workshop) { create(:workshop) }

    it "includes workshops whose rich text mentions the resource" do
      workshop.rhino_objective.update!(body: "<p>See it</p>")
      ActionTextMention.create!(action_text_rich_text: workshop.rhino_objective, mentionable: resource)

      expect(resource.connected_workshops).to contain_exactly(workshop)
    end

    it "includes workshops mentioned in the resource body" do
      resource.rhino_body.update!(body: "<p>See it</p>")
      ActionTextMention.create!(action_text_rich_text: resource.rhino_body, mentionable: workshop)

      expect(resource.connected_workshops).to contain_exactly(workshop)
    end

    it "lists a workshop mentioned in both directions once" do
      workshop.rhino_objective.update!(body: "<p>See it</p>")
      ActionTextMention.create!(action_text_rich_text: workshop.rhino_objective, mentionable: resource)
      resource.rhino_body.update!(body: "<p>See it</p>")
      ActionTextMention.create!(action_text_rich_text: resource.rhino_body, mentionable: workshop)

      expect(resource.connected_workshops.to_a).to eq([ workshop ])
    end

    it "excludes unrelated workshops" do
      create(:workshop)

      expect(resource.connected_workshops).to be_empty
    end
  end
end
