# A funder's private impact page: anyone with the slug URL sees the funder's grants
# and who they funded; the access code unlocks the people's applications and stories.
class FunderLink < ApplicationRecord
  CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789".chars.freeze
  CODE_LENGTH = 6

  belongs_to :funder, polymorphic: true
  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :updated_by, class_name: "User", optional: true

  before_validation :generate_slug, :generate_access_code, on: :create

  validates :funder_type, inclusion: { in: Grant::FUNDER_TYPES }
  validates :funder_id, uniqueness: { scope: :funder_type }
  validates :slug, presence: true, uniqueness: true
  validates :access_code, presence: true

  def self.for(funder)
    find_or_create_by!(funder:)
  rescue ActiveRecord::RecordNotUnique
    find_by!(funder:)
  end

  def grants
    Grant.where(funder:)
  end

  def code_matches?(code)
    code.present? && ActiveSupport::SecurityUtils.secure_compare(access_code, self.class.normalize_code(code))
  end

  def self.normalize_code(code)
    code.to_s.upcase.gsub(/[^A-Z0-9]/, "")
  end

  private

  def generate_slug
    self.slug ||= loop do
      candidate = SecureRandom.urlsafe_base64(16)
      break candidate unless self.class.exists?(slug: candidate)
    end
  end

  def generate_access_code
    self.access_code ||= Array.new(CODE_LENGTH) { CODE_ALPHABET.sample(random: SecureRandom) }.join
  end
end
