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
    it "marks the steps an account without access hasn't reached as pending" do
      user = build(:user, :unconfirmed, created_at: Time.zone.local(2026, 10, 3, 12))

      milestones = user.decorate.account_milestones

      expect(milestones.map(&:state)).to eq(%i[reached pending pending pending])
      expect(milestones.map(&:label)).to eq([ "Created", "No access yet", "Not confirmed yet", "No logins yet" ])
      expect(milestones.map(&:date)).to eq([ "Oct 3, 2026", nil, nil, nil ])
    end

    it "counts an undated created step as reached when a later one is" do
      user = build(:user, created_at: nil, current_sign_in_at: Time.zone.local(2026, 11, 20, 12))

      milestones = user.decorate.account_milestones

      expect(milestones.map(&:state)).to eq(%i[reached pending reached reached])
      expect(milestones.last.label).to eq("Current login")
      expect(milestones.last.date).to eq("Nov 20, 2026")
    end

    it "shows access revoked with the date and actor" do
      user = create(:user)
      admin = create(:user, :admin)
      AccountRoles.grant!(user, :basic)
      AccountRoles.end!(user, :basic, reason: "revoked", by: admin)

      milestone = user.reload.decorate.account_milestones[1]

      expect(milestone.state).to eq(:admin_revoked)
      expect(milestone.label).to eq("Access revoked")
      expect(milestone.date).to eq(Time.current.strftime("%b %-d, %Y"))
      expect(milestone.detail).to start_with("By ")
    end

    it "keeps access pending when the account is confirmed without an access role" do
      user = build(:user, confirmed_at: Time.zone.local(2026, 11, 12, 12))

      milestone = user.decorate.account_milestones[1]

      expect(milestone.state).to eq(:pending)
      expect(milestone.label).to eq("No access yet")
    end

    it "dates the last login from the latest sign-in, not the one before it" do
      user = build(:user, current_sign_in_at: Time.zone.local(2026, 11, 20, 12), last_sign_in_at: Time.zone.local(2026, 1, 2, 12))

      expect(user.decorate.account_milestones.last.date).to eq("Nov 20, 2026")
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

    it "reads locked and no access" do
      user = build(:user, locked_at: Time.zone.local(2026, 11, 12, 12), failed_attempts: Devise.maximum_attempts,
                          confirmed_at: nil, created_at: Time.zone.local(2026, 10, 3, 12)).decorate

      expect(user.account_states).to eq([ :no_access, :locked ])
      expect(user.account_states.map { |state| user.account_state_detail(state) })
        .to eq([ "Created Oct 3, 2026", "#{Devise.maximum_attempts} failed logins · Nov 12, 2026" ])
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
    it "slots admin changes in by date, ahead of a lock" do
      user = create(:user, created_at: Time.zone.local(2024, 1, 8, 12),
                    confirmed_at: Time.zone.local(2024, 1, 11, 12), current_sign_in_at: Time.zone.local(2026, 11, 2, 12),
                    locked_at: Time.zone.local(2026, 11, 12, 12))
      AccountRoles.grant!(user, :basic)
      user.roles.find_by(role: "basic").update_columns(granted_at: Time.zone.local(2024, 1, 9, 12))
      granter = create(:user, :with_person)
      [ [ "auth.admin_granted", Time.zone.local(2025, 3, 3, 12) ], [ "auth.admin_revoked", Time.zone.local(2026, 11, 5, 12) ] ].each do |name, time|
        create(:ahoy_event, name:, time:, user: granter, properties: { resource_type: "User", resource_id: user.id })
      end

      timeline = user.reload.decorate.account_timeline

      expect(timeline.map(&:label)).to eq([ "Created", "Access granted", "Confirmed", "Made admin", "Current login", "Admin removed", "Locked" ])
      expect(timeline[3].detail).to eq("By #{granter.person.full_name}")
    end

    it "keeps an admin change ahead of steps not reached yet" do
      user = create(:user, :unconfirmed, :no_basic, created_at: Time.zone.local(2026, 10, 3, 12))
      create(:ahoy_event, name: "auth.admin_granted", time: Time.zone.local(2026, 10, 4, 12),
                          properties: { resource_type: "User", resource_id: user.id })

      expect(user.decorate.account_timeline.map(&:label)).to eq([ "Created", "Made admin", "No access yet", "Not confirmed yet", "No logins yet" ])
    end
  end

  describe "milestone details" do
    it "names who created the account and counts logins" do
      creator = create(:user, :with_person)
      user = create(:user, created_by: creator, sign_in_count: 1, current_sign_in_at: Time.current)

      details = user.decorate.account_milestones.map(&:detail)

      expect(details).to eq([ "By #{creator.person.full_name}", nil, nil, "1 login" ])
    end
  end
end
