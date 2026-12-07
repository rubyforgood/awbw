# frozen_string_literal: true

require "rails_helper"

RSpec.describe BulkInviteService do
  before { allow($stdout).to receive(:puts) }

  describe ".call" do
    it "delegates to a new instance" do
      user = create(:user, :unconfirmed, :no_basic)
      results = described_class.call(ids: [ user.id ], dry_run: true)

      expect(results[:missing_ids]).to be_empty
    end
  end

  describe "#call" do
    context "when no users are found" do
      it "returns empty results with missing IDs" do
        results = described_class.call(ids: [ 999_999 ])

        expect(results[:sent_ids]).to be_empty
        expect(results[:failed]).to be_empty
        expect(results[:missing_ids]).to eq([ 999_999 ])
      end
    end

    context "with dry_run" do
      it "does not grant access or enqueue mail" do
        user = create(:user, :unconfirmed, :no_basic)

        expect {
          described_class.call(ids: [ user.id ], dry_run: true)
        }.not_to have_enqueued_mail(PasswordlessMailer, :sign_in)

        user.reload
        expect(user.has_role?(:basic)).to be(false)
        expect(user.passwordless_tokens.count).to eq(0)
      end

      it "returns user IDs that would be sent in dry_run_would_send" do
        user = create(:user, :unconfirmed, :no_basic)
        results = described_class.call(ids: [ user.id ], dry_run: true)

        expect(results[:dry_run_would_send_ids]).to eq([ user.id ])
        expect(results).not_to have_key(:sent_ids)
        expect(results).not_to have_key(:failed)
      end
    end

    context "with valid users" do
      it "grants basic and issues a sign-in code" do
        user = create(:user, :unconfirmed, :no_basic)
        described_class.call(ids: [ user.id ])

        user.reload
        expect(user.has_role?(:basic)).to be(true)
        expect(user.passwordless_tokens.available.count).to eq(1)
      end

      it "enqueues the sign-in email per user" do
        users = create_list(:user, 3, :unconfirmed, :no_basic)

        expect {
          described_class.call(ids: users.map(&:id))
        }.to have_enqueued_mail(PasswordlessMailer, :sign_in).exactly(3).times
      end

      it "returns sent user IDs in results" do
        user = create(:user, :unconfirmed, :no_basic)
        results = described_class.call(ids: [ user.id ])

        expect(results[:sent_ids]).to eq([ user.id ])
      end

      it "threads the sender through for attribution" do
        user = create(:user, :unconfirmed, :no_basic)
        sender = create(:user)

        expect(AccountInviter).to receive(:call).with(user, sender: sender, bulk: true)

        described_class.call(ids: [ user.id ], sender: sender)
      end

      it "passes a nil sender when none is given" do
        user = create(:user, :unconfirmed, :no_basic)

        expect(AccountInviter).to receive(:call).with(user, sender: nil, bulk: true)

        described_class.call(ids: [ user.id ])
      end
    end

    context "with users who already have portal access" do
      it "skips them and reports them" do
        invited_user = create(:user)
        uninvited_user = create(:user, :unconfirmed, :no_basic)
        AccountRoles.grant!(invited_user, :basic)

        results = described_class.call(ids: [ invited_user.id, uninvited_user.id ])

        expect(results[:already_invited_ids]).to eq([ invited_user.id ])
        expect(results[:sent_ids]).to eq([ uninvited_user.id ])
      end

      it "does not enqueue mail for them" do
        invited_user = create(:user)
        AccountRoles.grant!(invited_user, :basic)

        expect {
          described_class.call(ids: [ invited_user.id ])
        }.not_to have_enqueued_mail(PasswordlessMailer, :sign_in)
      end

      it "sends to a super user who has no basic access" do
        super_user = create(:user, :no_basic, super_user: true)

        results = described_class.call(ids: [ super_user.id ])

        expect(results[:sent_ids]).to eq([ super_user.id ])
        expect(super_user.reload.has_role?(:basic)).to be(true)
      end
    end

    context "with a mix of valid and invalid IDs" do
      it "reports missing IDs and still processes valid ones" do
        user = create(:user, :unconfirmed, :no_basic)
        results = described_class.call(ids: [ user.id, 999_999 ])

        expect(results[:missing_ids]).to eq([ 999_999 ])
        expect(results[:sent_ids].size).to eq(1)
      end
    end

    context "when a user fails" do
      it "records the failure and continues processing remaining users" do
        bad_user, good_user = create_list(:user, 2, :unconfirmed, :no_basic)

        call_count = 0
        allow(AccountInviter).to receive(:call).and_wrap_original do |method, *args, **kwargs|
          call_count += 1
          raise StandardError, "boom" if call_count == 1
          method.call(*args, **kwargs)
        end

        results = described_class.call(ids: [ bad_user.id, good_user.id ])

        expect(results[:failed].size).to eq(1)
        expect(results[:failed].first).to include(id: bad_user.id, error: "boom")
        expect(results[:sent_ids]).to eq([ good_user.id ])
      end

      it "does not roll back other users' transactions" do
        bad_user, good_user = create_list(:user, 2, :unconfirmed, :no_basic)

        call_count = 0
        allow(AccountInviter).to receive(:call).and_wrap_original do |method, *args, **kwargs|
          call_count += 1
          raise StandardError, "boom" if call_count == 1
          method.call(*args, **kwargs)
        end

        described_class.call(ids: [ bad_user.id, good_user.id ])

        good_user.reload
        expect(good_user.has_role?(:basic)).to be(true)
        expect(good_user.passwordless_tokens.available.count).to eq(1)
      end
    end
  end
end
