require "rails_helper"

RSpec.describe PasswordlessToken do
  let(:user) { create(:user) }

  describe ".issue!" do
    it "stores a digest and exposes the raw token" do
      token = described_class.issue!(user: user)

      expect(token.token).to match(/\A[2-9A-HJ-NP-Z]{6}\z/)
      expect(token.token_digest).to be_present
      expect(token.token_digest).not_to eq(token.token)
      expect(token).to be_available
      expect(token.identifier).to be_present
    end

    it "invalidates the previous available token" do
      first = described_class.issue!(user: user)
      second = described_class.issue!(user: user)

      expect(first.reload.claimed_at).to be_present
      expect(second).to be_available
    end
  end

  describe "#authenticate" do
    it "accepts the token case-insensitively" do
      token = described_class.issue!(user: user)

      expect(token.authenticate(token.token.downcase)).to be(true)
      expect(token.authenticate("AAAAAA")).to be(false)
    end
  end

  describe "#claim!" do
    it "claims the token once" do
      token = described_class.issue!(user: user)

      expect(token.claim!(token.token)).to be(true)
      expect(token.reload.claimed_at).to be_present
      expect(token.claim!(token.token)).to be(false)
    end

    it "counts wrong attempts and stops at the limit" do
      token = described_class.issue!(user: user)
      wrong = token.token == "AAAAAA" ? "BBBBBB" : "AAAAAA"

      described_class::MAX_ATTEMPTS.times do
        expect(token.claim!(wrong)).to be(false)
      end

      expect(token.reload.attempts).to eq(described_class::MAX_ATTEMPTS)
      expect(token.claim!(token.token)).to be(false)
    end

    it "rejects an expired token" do
      token = described_class.issue!(user: user)
      token.update_columns(timeout_at: 1.minute.ago)

      expect(token.claim!(token.token)).to be(false)
    end
  end
end
