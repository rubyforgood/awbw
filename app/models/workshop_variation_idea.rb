class WorkshopVariationIdea < ApplicationRecord
  include AuthorCreditable
  # The submitter is the author when none is named.
  credits_creator

  include SearchCop
  search_scope :search do
    attributes :name, :body
  end

  def self.search_by_params(params)
    results = is_a?(ActiveRecord::Relation) ? self : all
    results = results.search(params[:query]) if params[:query].present?
    results = results.where(id: by_credited_person_name(params[:author_name]).select("workshop_variation_ideas.id")) if params[:author_name].present?
    results = results.credited_to_person(Person.find_by(id: params[:credited_person_id])) if params[:credited_person_id].present?
    results = results.where(organization_id: params[:organization_id]) if params[:organization_id].present?
    results
  end

  has_rich_text :rhino_body

  belongs_to :author, class_name: "Person", inverse_of: :workshop_variation_ideas_as_author, optional: true
  belongs_to :created_by, class_name: "User"
  belongs_to :updated_by, class_name: "User"
  belongs_to :workshop
  belongs_to :organization, optional: true
  belongs_to :windows_type, optional: true
  has_many :bookmarks, as: :bookmarkable, dependent: :destroy
  has_many :notifications, as: :noticeable, dependent: :nullify
  has_many :comments, -> { newest_first }, as: :commentable, dependent: :destroy
  accepts_nested_attributes_for :comments, allow_destroy: true, reject_if: proc { |attrs| attrs["body"].blank? }
  has_many :workshop_variations, dependent: :nullify

  # Asset associations
  has_one :primary_asset, -> { where(type: "PrimaryAsset") },
          as: :owner, class_name: "PrimaryAsset", dependent: :destroy
  has_many :gallery_assets, -> { where(type: "GalleryAsset") },
           as: :owner, class_name: "GalleryAsset", dependent: :destroy
  has_many :assets, as: :owner, dependent: :destroy

  # Validations
  validates :name, presence: true, uniqueness: { scope: :workshop_id, case_sensitive: false }, length: { maximum: 255 }
  validates :youtube_url, length: { maximum: 255 }
  validates :created_by_id, presence: true
  validates :updated_by_id, presence: true
  validates :organization_id, presence: true
  validates :workshop_id, presence: true
  validates :windows_type_id, presence: true
  validates :permission_given, acceptance: true
  validates :rhino_body, presence: true

  # Nested attributes
  accepts_nested_attributes_for :primary_asset, allow_destroy: true, reject_if: :all_blank
  accepts_nested_attributes_for :gallery_assets, allow_destroy: true, reject_if: :all_blank

  # Scopes
  scope :workshop_id, ->(workshop_id) { where(workshop_id: workshop_id) if workshop_id.present? }

  def title
    name
  end
end
