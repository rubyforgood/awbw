module Api
  module V1
    class FeaturedStoriesController < Api::BaseController
      # GET /api/v1/featured_stories — publicly featured, never funder-only.
      #
      # [
      #   {
      #     "id": 298,
      #     "title": "Art Encouraging Connection",
      #     "windows_type": "Adult",
      #     "sectors": [{ "name": "Domestic Violence", "primary": true }],
      #     "audiences": [{ "name": "Adults", "primary": true }],
      #     "categories": {
      #       "EmotionalTheme": { "label": "Emotional theme", "tags": ["Self-Care"] }
      #     },
      #     "photo": "https://host/rails/active_storage/representations/.../card.webp",
      #     "link": "https://host/story_share/298-art-encouraging-connection"
      #   }
      # ]
      #
      # Published tags only; empty lists and nulls are kept.
      # `primary` marks the starred sector/audience — the only starrable tags.
      # `categories` keys on the type's stable name; `label` is the admin's
      # editable wording, so clients don't depend on the key.
      def index
        render json: stories.map { |story| serialize(story) }
      end

      private

      def stories
        Story.publicly_featured
             .not_funder_only
             .includes(:windows_type,
                       primary_asset: { file_attachment: :blob },
                       sectorable_items: :sector,
                       categorizable_items: { category: :category_type })
             .order(created_at: :desc, id: :desc)
      end

      def serialize(story)
        {
          id: story.id,
          title: story.title,
          windows_type: story.windows_type&.name,
          sectors: sector_tags(story),
          audiences: audience_tags(story),
          categories: category_tags(story),
          photo: photo_url(story),
          link: story_share_url(story)
        }
      end

      def sector_tags(story)
        story.sectorable_items
             .select { |item| item.sector&.published? }
             .sort_by { |item| [ item.is_primary? ? 0 : 1, item.sector.name.downcase ] }
             .map { |item| { name: item.sector.name, primary: item.is_primary? } }
      end

      def audience_tags(story)
        story.categorizable_items
             .select { |item| audience_category?(item.category) }
             .sort_by { |item| [ item.is_primary? ? 0 : 1, category_name(item.category).downcase ] }
             .map { |item| { name: category_name(item.category), primary: item.is_primary? } }
      end

      def category_tags(story)
        story.categorizable_items
             .select { |item| other_category?(item.category) }
             .group_by { |item| item.category.category_type.name }
             .sort_by { |name, _items| name }
             .to_h
             .transform_values do |items|
               type = items.first.category.category_type
               {
                 label: type.display_label,
                 tags: items.map { |item| category_name(item.category) }.sort_by(&:downcase)
               }
             end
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
