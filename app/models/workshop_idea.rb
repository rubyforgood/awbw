class WorkshopIdea < ApplicationRecord
  include AuthorCreditable
  include Communicable
  # The submitter is the author when none is named.
  credits_creator

  TIME_COLUMNS = %w[time_intro time_demonstration time_opening time_opening_circle time_warm_up time_creation time_closing].freeze

  belongs_to :author, class_name: "Person", inverse_of: :workshop_ideas_as_author, optional: true
  belongs_to :created_by, class_name: "User"
  belongs_to :updated_by, class_name: "User"
  belongs_to :windows_type
  belongs_to :organization, optional: true

  has_many :bookmarks, as: :bookmarkable, dependent: :destroy
  has_many :categorizable_items, dependent: :destroy, inverse_of: :categorizable, as: :categorizable
  has_many :sectorable_items, dependent: :destroy, inverse_of: :sectorable, as: :sectorable
  has_many :categories, through: :categorizable_items
  has_many :sectors, through: :sectorable_items
  has_many :comments, -> { newest_first }, as: :commentable, dependent: :destroy
  accepts_nested_attributes_for :comments, allow_destroy: true, reject_if: proc { |attrs| attrs["body"].blank? }
  has_many :workshops, dependent: :restrict_with_error
  # Images
  has_one_attached :header
  # Asset associations
  has_one :primary_asset, -> { where(type: "PrimaryAsset") },
          as: :owner, class_name: "PrimaryAsset", dependent: :destroy
  has_many :gallery_assets, -> { where(type: "GalleryAsset") },
           as: :owner, class_name: "GalleryAsset", dependent: :destroy
  has_many :assets, as: :owner, dependent: :destroy

  before_save :set_time_frame

  validates :title, presence: true, uniqueness: { case_sensitive: false }, length: { maximum: 255 }
  # Ideas filed before the checkbox existed stay editable.
  validates :permission_given, acceptance: { allow_nil: false }, on: :create

  def name
    title
  end

  def communications_email
    author_person&.preferred_email
  end

  # Nested attributes
  accepts_nested_attributes_for :primary_asset, reject_if: :all_blank, allow_destroy: true
  accepts_nested_attributes_for :gallery_assets, reject_if: :all_blank, allow_destroy: true

  has_rich_text :rhino_objective
  has_rich_text :rhino_materials
  has_rich_text :rhino_optional_materials
  has_rich_text :rhino_setup
  has_rich_text :rhino_introduction
  has_rich_text :rhino_opening_circle
  has_rich_text :rhino_demonstration
  has_rich_text :rhino_warm_up
  has_rich_text :rhino_visualization
  has_rich_text :rhino_creation
  has_rich_text :rhino_closing
  has_rich_text :rhino_notes
  has_rich_text :rhino_tips
  has_rich_text :rhino_misc1
  has_rich_text :rhino_misc2
  has_rich_text :rhino_extra_field

  has_rich_text :rhino_objective_spanish
  has_rich_text :rhino_materials_spanish
  has_rich_text :rhino_optional_materials_spanish
  has_rich_text :rhino_setup_spanish
  has_rich_text :rhino_introduction_spanish
  has_rich_text :rhino_opening_circle_spanish
  has_rich_text :rhino_demonstration_spanish
  has_rich_text :rhino_warm_up_spanish
  has_rich_text :rhino_visualization_spanish
  has_rich_text :rhino_creation_spanish
  has_rich_text :rhino_closing_spanish
  has_rich_text :rhino_notes_spanish
  has_rich_text :rhino_tips_spanish
  has_rich_text :rhino_misc1_spanish
  has_rich_text :rhino_misc2_spanish
  has_rich_text :rhino_extra_field_spanish

  # Scopes
  scope :title, ->(title) { where("workshop_ideas.title like ?", "%#{ title }%") }
  scope :author_name, ->(author_name) {
    where(id: by_credited_person_name(author_name).select("workshop_ideas.id"))
  }

  def self.search(params)
    results = is_a?(ActiveRecord::Relation) ? self : all
    results = results.title(params[:title]) if params[:title].present?
    results = results.author_name(params[:author_name]) if params[:author_name].present?
    results
  end

  def time_frame_total
    total_minutes = TIME_COLUMNS.sum { |column| self[column].to_i }

    return "00:00" if total_minutes == 0

    # Custom rounding: minimum 15 min, then nearest 15
    total_minutes = [ 15, (total_minutes / 15.0).round * 15 ].max

    hours, minutes = total_minutes.divmod(60)

    if hours.positive?
      "#{hours}:#{format('%02d', minutes)} hours"
    else
      "#{minutes} min"
    end
  end

  private

  def set_time_frame
    self.timeframe = time_frame_total
  end
end
