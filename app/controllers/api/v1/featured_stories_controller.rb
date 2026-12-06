module Api
  module V1
    class FeaturedStoriesController < Api::BaseController
      # GET /api/v1/featured_stories - publicly featured only.
      #
      # [
      #   {
      #     "id": 298,
      #     "title": "Art Encouraging Connection",
      #     "tags": {
      #       "primary_sector": "Domestic Violence",
      #       "primary_audience": "Adults",
      #       "categories": ["Self-Care"]
      #     },
      #     "photo": "https://host/rails/active_storage/representations/.../card.webp",
      #     "link": "https://host/story_share/298-art-encouraging-connection"
      #   }
      # ]
      #
      # Published tags only; empty lists and nulls are kept.
      # A story has at most one primary sector and one primary audience (the
      # only starrable tags), so each is a name or null. `categories` is the
      # flat list of the story's other published category names - audiences
      # are reported separately and never repeated here.
      def index
        render json: stories.map { |story| serialize(story) }
      end

      private

      def stories
        Story.publicly_featured
             .not_funder_only
             .includes(primary_asset: { file_attachment: :blob },
                       sectorable_items: :sector,
                       categorizable_items: { category: :category_type })
             .order(created_at: :desc, id: :desc)
      end

      def serialize(story)
        {
          id: story.id,
          title: story.title,
          tags: {
            primary_sector: primary_sector(story),
            primary_audience: primary_audience(story),
            categories: category_names(story)
          },
          photo: photo_url(story),
          link: story_share_url(story)
        }
      end

      def primary_sector(story)
        item = story.sectorable_items.find { |i| i.is_primary? && i.sector&.published? }
        item&.sector&.name
      end

      def primary_audience(story)
        item = story.categorizable_items.find { |i| i.is_primary? && audience_category?(i.category) }
        item && category_name(item.category)
      end

      def category_names(story)
        story.categorizable_items
             .select { |item| other_category?(item.category) }
             .map { |item| category_name(item.category) }
             .sort_by(&:downcase)
      end

      def audience_category?(category)
        published_category?(category) &&
          category.category_type.name.in?(CategoriesTaggable::AUDIENCE_CATEGORY_TYPES)
      end

      def other_category?(category)
        published_category?(category) &&
          !category.category_type.name.in?(CategoriesTaggable::AUDIENCE_CATEGORY_TYPES)
      end

      def published_category?(category)
        category.present? && category.published? && category.category_type&.published?
      end

      def category_name(category)
        category.name.to_s.chomp("_")
      end

      def photo_url(story)
        file = story.primary_asset&.file
        return unless file&.attached? && file.variable?

        rails_representation_url(file.variant(:card))
      end
    end
  end
end
