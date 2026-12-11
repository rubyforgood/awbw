class PasswordlessToken < ApplicationRecord
  TOKEN_LENGTH = 6
  ALPHABET = %w[2 3 4 5 6 7 8 9 A B C D E F G H J K L M N P Q R S T U V W X Y Z].freeze
  TTL = 30.minutes
  MAX_ATTEMPTS = 5
  RESEND_THROTTLE = 60.seconds
  RETENTION = 1.year

  belongs_to :user

  attr_reader :token

  scope :available, -> { where(claimed_at: nil).where("timeout_at > ?", Time.current) }
  scope :purgeable, -> { where(created_at: ...RETENTION.ago) }

  def self.issue!(user:, ip: nil)
    transaction do
      user.passwordless_tokens.available.update_all(claimed_at: Time.current, updated_at: Time.current)
      record = user.passwordless_tokens.new(
        identifier: SecureRandom.uuid,
        timeout_at: TTL.from_now,
        requested_ip: ip
      )
      record.token = generate_token
      record.save!
      record
    end
  end

  def self.generate_token
    Array.new(TOKEN_LENGTH) { ALPHABET[SecureRandom.random_number(ALPHABET.size)] }.join
  end

  def self.digest(token)
    OpenSSL::HMAC.hexdigest("SHA256", key, token.to_s.upcase)
  end

  def self.key
    @key ||= Rails.application.key_generator.generate_key("passwordless_tokens")
  end

  def token=(plaintext)
    @token = plaintext.to_s.upcase
    self.token_digest = self.class.digest(@token)
  end

  def authenticate(token)
    return false if token.blank? || token_digest.blank?

    ActiveSupport::SecurityUtils.secure_compare(token_digest, self.class.digest(token))
  end

  def claim!(token)
    return false unless available? && attempts < MAX_ATTEMPTS

    if authenticate(token)
      self.class.where(id: id, claimed_at: nil).update_all(claimed_at: Time.current) == 1
    else
      increment!(:attempts)
      false
    end
  end

  def available? = claimed_at.nil? && !timed_out?
  def timed_out? = timeout_at <= Time.current
end
