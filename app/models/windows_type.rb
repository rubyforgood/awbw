class WindowsType < ApplicationRecord
  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :updated_by, class_name: "User", optional: true

  TYPES = [ "Adult", "Children", "Combined" ]

  has_many :categorizable_items, dependent: :destroy, as: :categorizable
  has_many :form_builders
  has_many :workshop_monthly_reports
  has_many :workshops

  # has_many :through
  has_many :age_ranges, -> { joins(:category_type).where(category_types: { name: "AgeRange" })
                                                  .order(Arel.sql("categories.position ASC, categories.name ASC")) },
           through: :categorizable_items,
           source: :category # needs to be after has_many :categorizable_items
  has_many :categories, through: :categorizable_items
  has_many :category_types, through: :categories

  validates :name, presence: true, length: { maximum: 255 }
  validates :short_name, presence: true
end
