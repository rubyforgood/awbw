require "rails_helper"

RSpec.describe UserDecorator do
  describe "#access_statuses" do
    it "is empty for a login that can sign in" do
      expect(build(:user).decorate.access_statuses).to eq([])
    end

    it "names every reason a login can't sign in" do
      user = build(:user, :unconfirmed, :locked, inactive: true)

      expect(user.decorate.access_statuses).to eq(%w[Inactive Locked Unconfirmed])
    end
  end

  describe "#sign_in_blocks" do
    it "names what staff must undo before the login can sign in, leaving confirmation to the invite" do
      expect(build(:user, :unconfirmed, :locked, inactive: true).decorate.sign_in_blocks).to eq(%w[deactivated locked])
      expect(build(:user, :unconfirmed).decorate.sign_in_blocks).to eq([])
    end
  end

  describe "#last_login_label" do
    it "dates the last sign-in" do
      user = build(:user, last_sign_in_at: Time.zone.local(2026, 10, 3, 12))

      expect(user.decorate.last_login_label).to eq("Last logged in Oct 3, 2026")
    end

    it "says when the login has never signed in" do
      expect(build(:user, last_sign_in_at: nil).decorate.last_login_label).to eq("Never logged in")
    end
  end

  describe "#access_label" do
    it "dates the access grant from the basic role" do
      user = create(:user)
      AccountRoles.grant!(user, :basic)
      user.roles.find_by(role: "basic").update_columns(granted_at: Time.zone.local(2026, 9, 1, 12))

      expect(user.reload.decorate.access_label).to eq("Access granted Sep 1, 2026")
    end

    it "is nil without an access role" do
      expect(build(:user).decorate.access_label).to be_nil
    end
  end

  describe "#account_milestones" do
    it "marks confirmation pending on an account that hasn't confirmed" do
      user = build(:user, :unconfirmed, created_at: Time.zone.local(2026, 10, 3, 12))

      milestones = user.decorate.account_milestones

      expect(milestones.map(&:state)).to eq(%i[reached pending])
      expect(milestones.map(&:label)).to eq([ "Created", "Not confirmed yet" ])
      expect(milestones.map(&:date)).to eq([ "Oct 3, 2026", nil ])
    end

    it "counts an undated created step as reached when a later one is" do
      user = build(:user, created_at: nil, confirmed_at: Time.zone.local(2026, 11, 20, 12))

      milestones = user.decorate.account_milestones

      expect(milestones.map(&:state)).to eq(%i[reached reached])
      expect(milestones.last.label).to eq("Confirmed")
      expect(milestones.last.date).to eq("Nov 20, 2026")
    end
  end

  describe "#last_login_summary" do
    it "dates the latest sign-in, not the one before it" do
      user = build(:user, current_sign_in_at: Time.zone.local(2026, 11, 20, 12), last_sign_in_at: Time.zone.local(2026, 1, 2, 12))

      expect(user.decorate.last_login_summary).to eq("Last login Nov 20, 2026")
    end

    it "counts the logins" do
      user = build(:user, last_sign_in_at: Time.zone.local(2026, 10, 15, 12), sign_in_count: 33)

      expect(user.decorate.last_login_summary).to eq("Last login Oct 15, 2026 · 33 logins")
    end

    it "says when the login has never signed in" do
      expect(build(:user, current_sign_in_at: nil, last_sign_in_at: nil).decorate.last_login_summary).to eq("Never logged in")
    end
  end

  describe "#account_stop" do
    it "is nil for a login that can sign in" do
      expect(build(:user).decorate.account_stop).to be_nil
    end

    it "counts failed logins when they locked the account" do
      user = build(:user, locked_at: Time.zone.local(2026, 11, 12, 12), failed_attempts: Devise.maximum_attempts)

      stop = user.decorate.account_stop

      expect([ stop.label, stop.date, stop.detail, stop.state ])
        .to eq([ "Locked", "Nov 12, 2026", "#{Devise.maximum_attempts} failed logins", :locked ])
    end

    it "credits staff when the account was locked by hand with no record of who" do
      user = build(:user, locked_at: Time.current, failed_attempts: 0)

      expect(user.decorate.account_stop.detail).to eq("By staff")
    end

    it "names the staff member who locked the account" do
      user = create(:user, locked_at: Time.current, failed_attempts: 0)
      locker = create(:user, :with_person)
      create(:ahoy_event, name: "auth.account_locked", user: locker, properties: { resource_type: "User", resource_id: user.id })

      expect(user.decorate.account_stop.detail).to eq("By #{locker.person.full_name}")
    end

    it "ends on inactive, ahead of a lock" do
      user = build(:user, :locked, inactive: true)

      expect(user.decorate.account_stop.label).to eq("Inactive")
    end
  end

  describe "#account_states and #account_state_detail" do
    it "reads inactive ahead of a lock" do
      user = build(:user, inactive: true, locked_at: Time.current, current_sign_in_at: Time.zone.local(2025, 3, 3, 12)).decorate

      expect(user.account_states).to eq([ :no_access, :inactive ])
      expect(user.account_state_detail(:inactive)).to eq("Deactivated by staff")
    end

    it "reads locked by failed logins" do
      user = build(:user, locked_at: Time.zone.local(2026, 11, 12, 12), failed_attempts: Devise.maximum_attempts,
                          current_sign_in_at: Time.zone.local(2026, 11, 2, 12)).decorate

      expect(user.account_states).to eq([ :no_access, :locked ])
      expect(user.account_state_detail(:locked)).to eq("#{Devise.maximum_attempts} failed logins · Nov 12, 2026")
    end

    it "reads no access" do
      user = build(:user, confirmed_at: nil, created_at: Time.zone.local(2026, 10, 3, 12)).decorate

      expect(user.account_states).to eq([ :no_access ])
      expect(user.account_state_detail(:no_access)).to eq("Created Oct 3, 2026")
    end

    it "reads never logged in once access is granted" do
      user = create(:user, confirmed_at: Time.zone.local(2026, 11, 12, 12))
      AccountRoles.grant!(user, :basic)
      user.roles.find_by(role: "basic").update_columns(granted_at: Time.zone.local(2026, 11, 12, 12))

      decorated = user.reload.decorate
      expect(decorated.account_states).to eq([ :never_logged_in ])
      expect(decorated.account_state_detail(:never_logged_in)).to eq("Access granted Nov 12, 2026")
    end

    it "reads active" do
      user = create(:user, current_sign_in_at: Time.zone.local(2026, 11, 20, 12))
      AccountRoles.grant!(user, :basic)

      decorated = user.reload.decorate
      expect(decorated.account_states).to eq([ :active ])
      expect(decorated.account_state_detail(:active)).to eq("Last login Nov 20, 2026")
    end

    it "reads unconfirmed once access is granted" do
      user = create(:user, :unconfirmed)

      decorated = user.reload.decorate
      expect(decorated.account_states).to eq([ :unconfirmed, :never_logged_in ])
      expect(decorated.account_state_detail(:unconfirmed)).to eq("Login email not confirmed")
    end

    it "does not call an unconfirmed, previously used account never logged in" do
      user = create(:user, :unconfirmed, current_sign_in_at: Time.zone.local(2026, 11, 20, 12))

      decorated = user.reload.decorate
      expect(decorated.account_states).to eq([ :unconfirmed ])
    end

    it "reads locked and no access" do
      user = build(:user, locked_at: Time.zone.local(2026, 11, 12, 12), failed_attempts: Devise.maximum_attempts,
                          confirmed_at: nil, created_at: Time.zone.local(2026, 10, 3, 12)).decorate

      expect(user.account_states).to eq([ :no_access, :locked ])
      expect(user.account_states.map { |state| user.account_state_detail(state) })
        .to eq([ "Created Oct 3, 2026", "#{Devise.maximum_attempts} failed logins · Nov 12, 2026" ])
    end
  end

  describe "#header_badges" do
    it "flags an unconfirmed login" do
      expect(build(:user, :unconfirmed).decorate.header_badges).to include("Unconfirmed")
    end

    it "does not flag a confirmed login" do
      expect(build(:user).decorate.header_badges).not_to include("Unconfirmed")
    end
  end

  describe "#admin_detail" do
    it "dates the latest admin grant and names who granted it" do
      user = create(:user, :admin)
      granter = create(:user, :with_person)
      create(:ahoy_event, name: "auth.admin_granted", user: granter, time: Time.zone.local(2025, 3, 3, 12),
             properties: { resource_type: "User", resource_id: user.id })

      expect(user.decorate.admin_detail).to eq("By #{granter.person.full_name} · Mar 3, 2025")
    end

    it "says when the grant predates tracking" do
      expect(create(:user, :admin).decorate.admin_detail).to eq("Date not recorded")
    end
  end

  describe "#account_timeline" do
    it "reads created then confirmed, leaving access out when it came with the account" do
      user = create(:user)

      timeline = user.reload.decorate.account_timeline

      expect(timeline.map(&:label)).to eq([ "Created", "Confirmed" ])
      expect(timeline.map(&:state)).to eq(%i[reached reached])
    end

    it "adds access granted when it came after the account existed" do
      user = create(:user, :no_basic, created_at: Time.zone.local(2026, 10, 3, 12),
                    confirmed_at: Time.zone.local(2026, 10, 4, 12))
      granter = create(:user, :with_person)
      AccountRoles.grant!(user, :basic, by: granter)

      timeline = user.reload.decorate.account_timeline

      expect(timeline.map(&:label)).to eq([ "Created", "Confirmed", "Access granted" ])
      expect(timeline.last.detail).to eq("By #{granter.person.full_name}")
    end

    it "ends on no access yet when basic was never granted" do
      user = create(:user, :unconfirmed, :no_basic)

      timeline = user.reload.decorate.account_timeline

      expect(timeline.map(&:label)).to eq([ "Created", "Not confirmed yet", "No access yet" ])
      expect(timeline.last.state).to eq(:pending)
    end

    it "shows revoked access with the date and actor" do
      user = create(:user)
      admin = create(:user, :with_person)
      AccountRoles.end!(user, :basic, reason: "revoked", by: admin)

      milestone = user.reload.decorate.account_timeline.last

      expect(milestone.state).to eq(:revoked)
      expect(milestone.label).to eq("Access revoked")
      expect(milestone.date).to eq(Time.current.strftime("%b %-d, %Y"))
      expect(milestone.detail).to eq("By #{admin.person.full_name}")
    end

    it "shows a current super admin once, after the confirmed step" do
      granter = create(:user, :with_person)
      user = create(:user, :no_basic)
      AccountRoles.grant!(user, :super_admin, by: granter)
      user.update!(super_user: true)

      timeline = user.reload.decorate.account_timeline

      expect(timeline.map(&:label)).to eq([ "Created", "Confirmed", "Super admin" ])
      expect(timeline.last.date).to eq(Time.current.strftime("%b %-d, %Y"))
      expect(timeline.last.detail).to eq("By #{granter.person.full_name}")
    end

    it "dates a legacy admin from the grant event, or says it predates tracking" do
      user = create(:user, :admin)
      granter = create(:user, :with_person)
      create(:ahoy_event, name: "auth.admin_granted", user: granter, time: Time.zone.local(2025, 3, 3, 12),
             properties: { resource_type: "User", resource_id: user.id })

      milestone = user.reload.decorate.account_timeline.detect { |step| step.label == "Super admin" }

      expect([ milestone.label, milestone.date, milestone.detail ])
        .to eq([ "Super admin", "Mar 3, 2025", "By #{granter.person.full_name}" ])
      expect(create(:user, :admin).decorate.account_timeline.last.detail).to eq("Date not recorded")
    end

    it "leaves removed admin history in account activity, not the timeline" do
      user = create(:user)
      create(:ahoy_event, name: "auth.admin_granted", time: Time.zone.local(2025, 3, 3, 12),
             properties: { resource_type: "User", resource_id: user.id })
      create(:ahoy_event, name: "auth.admin_revoked", time: Time.zone.local(2026, 11, 5, 12),
             properties: { resource_type: "User", resource_id: user.id })

      expect(user.reload.decorate.account_timeline.map(&:label)).to eq([ "Created", "Confirmed" ])
    end

    it "ends on a lock after the current-state steps" do
      user = create(:user, locked_at: Time.zone.local(2026, 11, 12, 12))

      expect(user.decorate.account_timeline.last.label).to eq("Locked")
    end
  end

  describe "milestone details" do
    it "names who created the account" do
      creator = create(:user, :with_person)
      user = create(:user, created_by: creator)

      details = user.decorate.account_milestones.map(&:detail)

      expect(details).to eq([ "By #{creator.person.full_name}", nil ])
    end
  end
end
