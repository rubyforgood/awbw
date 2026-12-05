require "rails_helper"

RSpec.describe "/api/v1/featured_stories", type: :request do
  def payload
    JSON.parse(response.body)
  end

  def featured_story(**attrs)
    create(:story, :published, :publicly_visible, :publicly_featured, **attrs)
  end

  describe "GET /api/v1/featured_stories" do
    it "returns only published, publicly visible, publicly featured, non-funder-only stories" do
      included = featured_story(title: "Included #{SecureRandom.hex(4)}")
      create(:story, :published, :publicly_visible, title: "Not featured #{SecureRandom.hex(4)}")
      create(:story, :published, :publicly_featured, title: "Not publicly visible #{SecureRandom.hex(4)}")
      create(:story, :publicly_visible, :publicly_featured, title: "Unpublished #{SecureRandom.hex(4)}")
      create(:story, :published, :publicly_visible, :publicly_featured, :funder_only,
             title: "Funder only #{SecureRandom.hex(4)}")

      get api_v1_featured_stories_path

      expect(response.media_type).to eq("application/json")
      expect(payload.map { |story| story["id"] }).to eq([ included.id ])
    end

    it "orders stories newest first" do
      older = featured_story(title: "Older #{SecureRandom.hex(4)}", created_at: 2.days.ago)
      newer = featured_story(title: "Newer #{SecureRandom.hex(4)}", created_at: 1.day.ago)

      get api_v1_featured_stories_path

      expect(payload.map { |story| story["id"] }).to eq([ newer.id, older.id ])
    end

    it "returns the story's fields" do
      story = featured_story(title: "A featured story #{SecureRandom.hex(4)}")

      get api_v1_featured_stories_path

      expect(payload.first).to include(
        "id" => story.id,
        "title" => story.title,
        "windows_type" => story.windows_type.name,
        "sectors" => [],
        "audiences" => [],
        "categories" => {},
        "photo" => nil,
        "link" => story_share_url(story)
      )
    end

    describe "tags" do
      let(:age_type) { create(:category_type, name: "AgeRange", published: true) }
      let(:population_type) do
        create(:category_type, name: "StoryPopulation", published: true, display_text: "Who is your story about?")
      end
      let(:theme_type) { create(:category_type, name: "EmotionalTheme", published: true, display_text: "Emotional theme") }
      let(:focus_type) { create(:category_type, name: "Focus", published: true) }

      it "returns published sectors, primary first" do
        story = featured_story
        primary_sector = create(:sector, :published, name: "Zulu sector")
        secondary_sector = create(:sector, :published, name: "Alpha sector")
        hidden_sector = create(:sector, :unpublished, name: "Hidden sector")
        create(:sectorable_item, sector: secondary_sector, sectorable: story)
        create(:sectorable_item, sector: primary_sector, sectorable: story, is_primary: true)
        create(:sectorable_item, sector: hidden_sector, sectorable: story)

        get api_v1_featured_stories_path

        expect(payload.first["sectors"]).to eq([
          { "name" => "Zulu sector", "primary" => true },
          { "name" => "Alpha sector", "primary" => false }
        ])
      end

      it "returns published audiences (age ranges and story populations), primary first" do
        story = featured_story
        adults = create(:category, :published, name: "Adults", category_type: age_type)
        self_category = create(:category, :published, name: "Self", category_type: population_type)
        hidden = create(:category, name: "Hidden audience", category_type: age_type)
        create(:categorizable_item, category: adults, categorizable: story, is_primary: true)
        create(:categorizable_item, category: self_category, categorizable: story)
        create(:categorizable_item, category: hidden, categorizable: story)

        get api_v1_featured_stories_path

        expect(payload.first["audiences"]).to eq([
          { "name" => "Adults", "primary" => true },
          { "name" => "Self", "primary" => false }
        ])
      end

      it "groups other published categories by stable type name with the display label" do
        story = featured_story
        self_care = create(:category, :published, name: "Self-Care", category_type: theme_type)
        grief = create(:category, :published, name: "Grief", category_type: theme_type)
        cultural = create(:category, :published, name: "Cultural Issues", category_type: focus_type)
        hidden = create(:category, name: "Hidden theme", category_type: theme_type)
        hidden_type = create(:category_type, name: "ArtType", published: false)
        hidden_type_category = create(:category, :published, name: "Hidden type tag", category_type: hidden_type)

        [ self_care, grief, cultural, hidden, hidden_type_category ].each do |category|
          create(:categorizable_item, category: category, categorizable: story)
        end

        get api_v1_featured_stories_path

        expect(payload.first["categories"]).to eq(
          "EmotionalTheme" => { "label" => "Emotional theme", "tags" => [ "Grief", "Self-Care" ] },
          "Focus" => { "label" => "Focus", "tags" => [ "Cultural Issues" ] }
        )
      end
    end

    it "returns the primary image's card URL" do
      story = featured_story
      create(:primary_asset, :with_file, owner: story)

      get api_v1_featured_stories_path

      photo = payload.first["photo"]
      expect(photo).to start_with("http")
      expect(photo).to include("/rails/active_storage/representations/")
    end
  end
end
