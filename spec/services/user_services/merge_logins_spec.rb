# frozen_string_literal: true

require "rails_helper"

RSpec.describe UserServices::MergeLogins do
  let(:person) { create(:person, user: nil) }
  let!(:keep) { create(:user, person: person, email: "keep@example.com") }
  let!(:delete) { create(:user, person: person, email: "old@example.com") }

  describe ".takes_pending_email?" do
    before { delete.update_columns(unconfirmed_email: "new@example.com", confirmation_token: "tok123") }

    it "is true for a confirmed keeper with no pending change of its own" do
      expect(described_class.takes_pending_email?(keep, delete)).to be(true)
    end

    it "is false when the deleted login has no pending change" do
      delete.update_columns(unconfirmed_email: nil)

      expect(described_class.takes_pending_email?(keep, delete)).to be(false)
    end

    it "is false when the keeper has its own pending change" do
      keep.update_columns(unconfirmed_email: "mine@example.com")

      expect(described_class.takes_pending_email?(keep, delete)).to be(false)
    end

    it "is false when the keeper is unconfirmed" do
      keep.update_columns(confirmed_at: nil)

      expect(described_class.takes_pending_email?(keep, delete)).to be(false)
    end

    it "is false when the pending email is already the keeper's" do
      delete.update_columns(unconfirmed_email: "KEEP@example.com")

      expect(described_class.takes_pending_email?(keep, delete)).to be(false)
    end
  end

  describe "#call" do
    it "hands the deleted login's pending email change to the keeper, so the emailed link confirms it" do
      sent_at = 2.days.ago.change(usec: 0)
      delete.update_columns(unconfirmed_email: "new@example.com", confirmation_token: "tok123", confirmation_sent_at: sent_at)

      described_class.new(keep, delete).call

      expect(User.exists?(delete.id)).to be(false)
      expect(keep.reload).to have_attributes(unconfirmed_email: "new@example.com", confirmation_token: "tok123", confirmation_sent_at: sent_at)
      expect(User.confirm_by_token("tok123").reload.email).to eq("new@example.com")
    end

    it "leaves the keeper's own pending change in place" do
      keep.update_columns(unconfirmed_email: "mine@example.com", confirmation_token: "mine")
      delete.update_columns(unconfirmed_email: "new@example.com", confirmation_token: "tok123")

      described_class.new(keep, delete).call

      expect(keep.reload).to have_attributes(unconfirmed_email: "mine@example.com", confirmation_token: "mine")
    end
  end
end
