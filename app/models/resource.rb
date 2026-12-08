class Resource < ApplicationRecord
  include AuthorCreditable, Featureable, Publishable, RemoteSearchable, TagFilterable, Trendable, WindowsTypeFilterable, RichTextSearchable
  credits_to_org
  remote_searchable_by :title
  include Rails.application.routes.url_helpers
  include ActionText::Attachable
  include Mentionable
  include FilemakerCoded

  # Define rich text fields for mentions functionality
  def self.mentionable_rich_text_fields
    [ :rhino_body ]
  end

  PUBLISHED_KINDS = [ "Handout", "Template", "Toolkit", "Form" ]
  # Kinds outside the library: hidden from the index unless an admin picks the
  # "Legacy" chip, which stands for all of them at once. FM Archive records are
  # neither, so the index never lists them.
  LEGACY_KINDS = [ "Resource", "Story", "LeaderSpotlight", "SectorImpact", "Theme", "Scholarship" ]
  KINDS = PUBLISHED_KINDS + LEGACY_KINDS + [ "FM Archive" ]

  # Kinds offered in the form's dropdown: the published kinds the library index
  # searches, plus the record's own kind so an unsearchable one (Story, Theme,
  # legacy Resource, …) stays selectable on records that already have it.
  # `all: true` (the edit page's admin=true param) offers every kind.
  def kind_options(all: false)
    return KINDS if all

    (PUBLISHED_KINDS + [ kind.presence ]).compact.uniq
  end

  # A kind the resource library index searches by default. Legacy kinds (admin
  # "Legacy" chip) render with admin-only styling.
  def library_kind?
    PUBLISHED_KINDS.include?(kind)
  end

  # Index sort options: label => param.
  SORT_OPTIONS = {
    "Featured" => "featured",
    "Created" => "created",
    "Modified" => "modified",
    "Title" => "title",
    "Kind" => "kind"
  }.freeze

  # The sort used when none is chosen: Title once the index is filtered to kinds
  # (a featured-first mix reads as random there), otherwise Featured.
  def self.default_sort(kinds)
    Array(kinds).compact_blank.any? ? "title" : "featured"
  end

  # Each role is a built-in job that one library Resource fills (certificate
  # artwork, the W-9, the training handouts), connected on the admin resource-roles
  # page. The file lives on a normal Resource, never committed to this public repo.
  CERTIFICATE_ROLES = %w[
    training_frame on_demand_frame ce_frame other_frame training_signatures ce_signatures
  ].freeze
  HANDOUT_ROLES = %w[
    training_handouts training_workshop_worksheets aha_moments participant_sharing_guide supervisor_letter
  ].freeze
  ROLES = (CERTIFICATE_ROLES + %w[w9] + HANDOUT_ROLES).freeze

  # The title each role was matched by before roles were connected — the lookup
  # fallback until every environment has connected its resources.
  LEGACY_ROLE_TITLES = {
    "training_frame" => "Training certificate frame",
    "on_demand_frame" => "On-demand certificate frame",
    "ce_frame" => "CE certificate frame",
    "other_frame" => "Event certificate frame",
    "training_signatures" => "Training certificate signatures",
    "ce_signatures" => "Training CE certificate signatures",
    "w9" => "W-9",
    "training_handouts" => "2-Day AWBW Facilitator Training Worksheets & Handouts",
    "training_workshop_worksheets" => "AWBW Training Workshop Worksheets",
    "aha_moments" => "Aha Moments",
    "participant_sharing_guide" => "Inviting and Responding to Participants' Sharing",
    "supervisor_letter" => "Letter to Supervisors"
  }.freeze

  # Certificate category (Event#certificate_category) → its frame role.
  CERTIFICATE_FRAME_ROLES = {
    training: "training_frame",
    on_demand: "on_demand_frame",
    other: "other_frame"
  }.freeze

  # The Resource filling a role — the one connected to it, else the legacy
  # title match. Nil when neither exists.
  def self.for_role(role)
    find_by(role:) || legacy_role_match(role)
  end

  def self.for_roles(roles)
    roles.filter_map { |role| for_role(role) }
  end

  def self.legacy_role_match(role)
    title = LEGACY_ROLE_TITLES[role]
    find_by(title:) if title
  end

  # The signature strip / frame image for each certificate role, or nil when
  # nothing fills it — the certificate then omits the signature or uses its
  # committed design rather than erroring.
  def self.training_certificate_signatures_file
    for_role("training_signatures")&.signature_file
  end

  def self.ce_certificate_signature_file
    for_role("ce_signatures")&.signature_file
  end

  def self.ce_certificate_frame_file
    for_role("ce_frame")&.frame_file
  end

  # The frame image for a certificate category (:training, :on_demand, :other), or nil.
  def self.certificate_frame_file(category)
    role = CERTIFICATE_FRAME_ROLES[category&.to_sym]
    for_role(role)&.frame_file if role
  end

  # The role this resource fills — its connected role, else the role its legacy
  # title stands for.
  def effective_role
    role || LEGACY_ROLE_TITLES.find { |_role, legacy_title| legacy_title.casecmp?(title.to_s) }&.first
  end

  # The first attached image on this resource (primary asset, then downloadable),
  # for use as a certificate signature strip or frame. Nil when nothing is attached.
  def signature_file
    [ primary_asset, downloadable_asset ].compact.map(&:file).find(&:attached?)
  end

  # signature_file when it's an image a certificate can draw as its frame — a PDF
  # or other file would render as a broken image, so the built-in design is used.
  def frame_file
    file = signature_file
    file if file&.image?
  end

  has_rich_text :rhino_body

  belongs_to :created_by, class_name: "User"
  belongs_to :updated_by, class_name: "User", optional: true
  belongs_to :author, class_name: "Person", optional: true
  belongs_to :windows_type, optional: true
  belongs_to :organization, optional: true
  has_one :form, as: :owner
  has_many :bookmarks, as: :bookmarkable, dependent: :destroy
  has_many :categorizable_items, dependent: :destroy, as: :categorizable
  has_many :reports, as: :owner
  has_many :sectorable_items, dependent: :destroy, as: :sectorable

  # has_many through
  has_many :categories, through: :categorizable_items
  has_many :related_workshops, through: :sectors, source: :workshops
  has_many :sectors, through: :sectorable_items, source: :sector

  # Asset associations
  has_one :primary_asset, -> { where(type: "PrimaryAsset") },
          as: :owner, class_name: "PrimaryAsset", dependent: :destroy
  has_many :gallery_assets, -> { where(type: "GalleryAsset") },
           as: :owner, class_name: "GalleryAsset", dependent: :destroy
  has_many :rich_text_assets, -> { where(type: "RichTextAsset") },
         as: :owner, class_name: "RichTextAsset", dependent: :destroy
  has_one :downloadable_asset, -> { where(type: "DownloadableAsset") },
         as: :owner, class_name: "DownloadableAsset", dependent: :destroy
  has_many :assets, as: :owner, dependent: :destroy

  has_many :action_text_mentions,
           as: :mentionable,
           dependent: :destroy

  has_many :action_text_rich_texts,
           through: :action_text_mentions

  # Default values
  attribute :published, :boolean, default: false
  attribute :hidden_from_search, :boolean, default: false

  # Blank out to nil so the unique index treats "not connected" as NULL (MySQL
  # allows many NULLs) rather than a shared empty string.
  normalizes :role, with: ->(value) { value.presence }

  # Validations
  validates :title, presence: true, uniqueness: { case_sensitive: false }, length: { maximum: 255 }
  validates :kind, presence: true
  validates :role, inclusion: { in: ROLES }, allow_nil: true

  # Nested attributes
  accepts_nested_attributes_for :primary_asset, reject_if: :all_blank, allow_destroy: true
  accepts_nested_attributes_for :downloadable_asset, reject_if: :all_blank, allow_destroy: true
  accepts_nested_attributes_for :gallery_assets, reject_if: :all_blank, allow_destroy: true
  accepts_nested_attributes_for :form, reject_if: :all_blank, allow_destroy: true
  accepts_nested_attributes_for :categorizable_items,
                                 allow_destroy: true,
                                 reject_if: proc { |resource| Resource.reject?(resource) }
  accepts_nested_attributes_for :sectorable_items,
                                 allow_destroy: true,
                                 reject_if: proc { |resource| Resource.reject?(resource) }

  include SearchCop
  search_scope :search do
    # The legacy author name is deliberately not indexed here. Author-name search —
    # person or legacy column — goes through `by_credited_person_name`, which is the
    # only path that honors the credit preference.
    attributes all: [ :title ]
    options :all, type: :text, default: true, default_operator: :or

    scope { join_rich_texts }
    attributes action_text_body: "action_text_rich_texts.plain_text_body"
    options :action_text_body, type: :text, default: true, default_operator: :or
  end

  # Fold the legacy free-text author into credit display, credited-name search,
  # and sort.
  def self.legacy_author_name_columns
    [ "resources.legacy_author_name" ]
  end

  def legacy_author_name_text
    legacy_author_name
  end

  # Scopes
  scope :by_created, -> { order(created_at: :desc) }
  scope :by_featured_first, -> { order(featured: :desc, created_at: :desc) }
  scope :sorted_by, ->(sort) {
    case sort.to_s
    when "created" then order(created_at: :desc)
    when "modified" then order(updated_at: :desc)
    when "title" then order(:title)
    when "kind" then order(:kind, :title)
    else by_featured_first
    end
  }
  scope :kinds, ->(kinds) {
    kinds = Array(kinds).flatten.map(&:to_s)
    where(kind: kinds) }
  scope :published_kinds, -> { where(kind: PUBLISHED_KINDS) }
  scope :published, ->(flag = nil) do
    value = flag.nil? || flag == "" ? true : ActiveModel::Type::Boolean.new.cast(flag)
    result = value ? published_kinds.where(published: true) : where(published: false)
  end
  scope :recent, -> { published.by_created }
  # Resources flagged hidden_from_search stay publicly accessible by direct link
  # but are excluded from non-admin portal searches and listings.
  scope :searchable, -> { where(hidden_from_search: false) }
  scope :sector_impact, -> { where(kind: "SectorImpact") }
  scope :scholarship, -> { where(kind: "Scholarship") }
  scope :story, -> { where(kind: [ "Story", "LeaderSpotlight" ]).order(created_at: :desc) }
  scope :theme, -> { where(kind: "Theme") }
  scope :title, ->(title) { where("title like ?", "%#{ title }%") }

  def self.search_by_params(params)
    resources = is_a?(ActiveRecord::Relation) ? self : all
    if params[:query].present?
      # SearchCop covers title + body; OR in the credited author name — person and
      # legacy column both — via id subqueries (isolated person joins).
      by_text = resources.search(params[:query]).select("resources.id")
      by_person = resources.by_credited_person_name(params[:query]).select("resources.id")
      resources = resources.where(id: by_text).or(resources.where(id: by_person))
    end
    resources = resources.sector_names_all(params[:sector_names_all]) if params[:sector_names_all].present?
    resources = resources.category_names_all(params[:category_names_all]) if params[:category_names_all].present?
    resources = resources.windows_type_name(params[:windows_type_name]) if params[:windows_type_name].present?
    resources = resources.title(params[:title]) if params[:title].present?
    resources = resources.kinds(params[:kinds]) if params[:kinds].present?
    resources = resources.authored_by(params[:author_id])
    resources = resources.where(organization_id: params[:organization_id]) if params[:organization_id].present?
    resources = resources.where(hidden_from_search: true) if ActiveModel::Type::Boolean.new.cast(params[:hidden_from_search])
    if visibility_params_present?(params)
      resources = apply_visibility_filters(resources, params)
    elsif params[:published].present?
      resources = resources.published(params[:published])
    end
    resources
  end

  def story?
    [ "Story", "LeaderSpotlight" ].include? self.kind
  end

  def connected_workshops
    connected_records(Workshop)
  end

  def custom_label_list
    "#{self.title} (#{self.kind.upcase})" unless self.kind.nil?
  end

  def name
    title || id
  end

  def type_enum
    types.map { |title| [ title.titleize, title ] }
  end

  def types
    [ "Resource", "LeaderSpotlight", "SectorImpact",
     "Story", "Theme", "Scholarship", "TemplateAndHandout",
     "ToolkitAndForm"
    ]
  end

  def year
    created_at.year
  end

  def month
    created_at.month
  end

  def published? # AR override
    self[:published] && PUBLISHED_KINDS.include?(kind)
  end

  ## ActionText:Attachable
  def attachable_content_type
    "application/vnd.active_record.resource"
  end

  private
  def self.reject?(resource)
    resource["_create"] == "0"
  end
end
