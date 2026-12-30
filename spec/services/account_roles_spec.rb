require "rails_helper"

RSpec.describe AccountRoles do
  let(:user) { create(:user, :no_basic) }
  let(:admin) { create(:user) }
  let(:organization) { create(:organization) }

  describe ".grant!" do
    it "creates a global role stamped with the actor" do
      role = described_class.grant!(user, :basic, by: admin)

      expect(role).to have_attributes(
        user: user,
        role: "basic",
        created_by: admin,
        updated_by: admin
      )
      expect(role.granted_at).to be_present
    end

    it "grants a resource role on the given record" do
      role = described_class.grant!(user, :manager, on: organization, by: admin)

      expect(role.roleable).to eq(organization)
      expect(user.has_role?(:manager, on: organization)).to be(true)
    end

    it "grants basic when granting a higher role" do
      described_class.grant!(user, :member)

      expect(user.reload.has_role?(:basic)).to be(true)
    end

    it "returns the existing active role without writing" do
      role = described_class.grant!(user, :basic, by: admin)
      role.update!(granted_at: 1.week.ago)

      expect(described_class.grant!(user, :basic, by: admin)).to eq(role)
      expect(role.reload.granted_at).to be_within(1.second).of(1.week.ago)
    end

    it "does not create a second row for the same scope" do
      described_class.grant!(user, :basic)
      described_class.grant!(user, :basic)

      expect(user.roles.where(role: "basic").count).to eq(1)
    end

    it "creates a new role row when regranting and preserves the ended row" do
      ended_role = described_class.grant!(user, :basic, by: admin)
      described_class.end!(user, :basic, reason: "revoked", by: admin)
      ended_at = ended_role.reload.ended_at

      new_role = described_class.grant!(user, :basic, by: admin)

      expect(new_role).not_to eq(ended_role)
      expect(new_role).to have_attributes(
        role: "basic",
        ended_at: nil,
        created_by: admin,
        updated_by: admin
      )
      expect(new_role.granted_at).to be_within(1.second).of(Time.current)
      expect(ended_role.reload).to have_attributes(
        ended_at: ended_at,
        ended_reason: "revoked",
        ended_by: admin
      )
    end
  end

  describe ".end!" do
    it "closes the active role with the reason and actor" do
      role = described_class.grant!(user, :basic)

      described_class.end!(user, :basic, reason: "revoked", by: admin)

      expect(role.reload).to have_attributes(
        ended_reason: "revoked",
        ended_by: admin,
        updated_by: admin
      )
      expect(role.ended_at).to be_present
    end

    it "logs access grant and revoke events" do
      expect(Analytics::LifecycleBuffer).to receive(:push).with(hash_including(name: "auth.access_granted")).once
      expect(Analytics::LifecycleBuffer).to receive(:push).with(hash_including(name: "auth.access_revoked")).once

      described_class.grant!(user, :basic)
      described_class.end!(user, :basic, reason: "revoked")
    end

    it "logs role grant and revoke events for non-basic roles" do
      described_class.grant!(user, :basic)

      expect(Analytics::LifecycleBuffer).to receive(:push)
        .with(hash_including(name: "auth.role_granted", properties: hash_including(role: "super_admin"))).once
      expect(Analytics::LifecycleBuffer).to receive(:push)
        .with(hash_including(name: "auth.role_revoked", properties: hash_including(role: "super_admin"))).once

      described_class.grant!(user, :super_admin)
      described_class.end!(user, :super_admin, reason: "Role changed")
    end

    it "does not end basic while a higher role is active" do
      described_class.grant!(user, :member)
      described_class.end!(user, :basic, reason: "revoked")

      expect(user.reload.has_role?(:basic)).to be(true)
    end

    it "does nothing when there is no active role" do
      role = described_class.grant!(user, :basic)
      described_class.end!(user, :basic, reason: "revoked")
      ended_at = role.reload.ended_at

      described_class.end!(user, :basic, reason: "revoked")

      expect(role.reload.ended_at).to eq(ended_at)
    end
  end
end
