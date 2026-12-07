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

  describe "#invited_label" do
    it "dates the invite" do
      user = build(:user, welcome_instructions_sent_at: Time.zone.local(2026, 9, 1, 12))

      expect(user.decorate.invited_label).to eq("Invited Sep 1, 2026")
    end

    it "is nil when no invite was sent" do
      expect(build(:user, welcome_instructions_sent_at: nil).decorate.invited_label).to be_nil
    end
  end

  describe "#account_milestones" do
    let(:sent) { Time.zone.local(2026, 11, 10, 12) }

    it "marks the steps an invited login hasn't reached as pending" do
      user = build(:user, :unconfirmed, created_at: Time.zone.local(2026, 10, 3, 12), welcome_instructions_sent_at: sent)

      milestones = user.decorate.account_milestones

      expect(milestones.map(&:state)).to eq(%i[reached reached pending pending])
      expect(milestones.map(&:label)).to eq([ "Created", "Invited", "Not confirmed yet", "No logins yet" ])
      expect(milestones.map(&:date)).to eq([ "Oct 3, 2026", "Nov 10, 2026", nil, nil ])
    end

    it "counts an undated step as reached when a later one is" do
      user = build(:user, welcome_instructions_sent_at: nil, current_sign_in_at: Time.zone.local(2026, 11, 20, 12))

      milestones = user.decorate.account_milestones

      expect(milestones.map(&:state)).to all(eq(:reached))
      expect(milestones.last.label).to eq("Current login")
      expect(milestones.last.date).to eq("Nov 20, 2026")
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

  describe "#password_reset_pending?" do
    it "is true while the reset link is still open" do
      user = build(:user, reset_password_token: "token", reset_password_sent_at: 1.day.ago)

      expect(user.decorate.password_reset_pending?).to be(true)
    end

    it "is false once the reset link has expired" do
      user = build(:user, reset_password_token: "token", reset_password_sent_at: (Devise.reset_password_within + 1.day).ago)

      expect(user.decorate.password_reset_pending?).to be(false)
    end
  end

  describe "#account_states and #account_state_detail" do
    {
      "inactive, ahead of a lock" => [ { inactive: true, locked_at: Time.current, current_sign_in_at: Time.zone.local(2025, 3, 3, 12) }, [ :inactive ], [ "Deactivated by staff" ] ],
      "locked by failed logins" => [ { locked_at: Time.zone.local(2026, 11, 12, 12), failed_attempts: Devise.maximum_attempts, current_sign_in_at: Time.zone.local(2026, 11, 2, 12) }, [ :locked ], [ "#{Devise.maximum_attempts} failed logins · Nov 12, 2026" ] ],
      "not invited" => [ { confirmed_at: nil, created_at: Time.zone.local(2026, 10, 3, 12) }, [ :not_invited ], [ "Created Oct 3, 2026" ] ],
      "invited" => [ { confirmed_at: nil, welcome_instructions_sent_at: Time.zone.local(2026, 11, 10, 12) }, [ :invited ], [ "Invited Nov 10, 2026" ] ],
      "never logged in" => [ { confirmed_at: Time.zone.local(2026, 11, 12, 12) }, [ :never_logged_in ], [ "Confirmed Nov 12, 2026" ] ],
      "active" => [ { current_sign_in_at: Time.zone.local(2026, 11, 20, 12) }, [ :active ], [ "Last login Nov 20, 2026" ] ],
      "locked and never invited" => [ { locked_at: Time.zone.local(2026, 11, 12, 12), failed_attempts: Devise.maximum_attempts, confirmed_at: nil, created_at: Time.zone.local(2026, 10, 3, 12) },
                                      [ :not_invited, :locked ], [ "Created Oct 3, 2026", "#{Devise.maximum_attempts} failed logins · Nov 12, 2026" ] ]
    }.each do |name, (attributes, states, details)|
      it "reads #{name}" do
        user = build(:user, **attributes).decorate

        expect(user.account_states).to eq(states)
        expect(states.map { |state| user.account_state_detail(state) }).to eq(details)
      end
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
      user = create(:user, created_at: Time.zone.local(2024, 1, 8, 12), welcome_instructions_sent_at: nil,
                    confirmed_at: Time.zone.local(2024, 1, 11, 12), current_sign_in_at: Time.zone.local(2026, 11, 2, 12),
                    locked_at: Time.zone.local(2026, 11, 12, 12))
      granter = create(:user, :with_person)
      [ [ "auth.admin_granted", Time.zone.local(2025, 3, 3, 12) ], [ "auth.admin_revoked", Time.zone.local(2026, 11, 5, 12) ] ].each do |name, time|
        create(:ahoy_event, name:, time:, user: granter, properties: { resource_type: "User", resource_id: user.id })
      end

      timeline = user.decorate.account_timeline

      expect(timeline.map(&:label)).to eq([ "Created", "Invited", "Confirmed", "Made admin", "Current login", "Admin removed", "Locked" ])
      expect(timeline[3].detail).to eq("By #{granter.person.full_name}")
    end

    it "keeps an admin change ahead of steps not reached yet" do
      user = create(:user, :unconfirmed, created_at: Time.zone.local(2026, 10, 3, 12))
      create(:ahoy_event, name: "auth.admin_granted", time: Time.zone.local(2026, 10, 4, 12),
                          properties: { resource_type: "User", resource_id: user.id })

      expect(user.decorate.account_timeline.map(&:label)).to eq([ "Created", "Made admin", "Not invited yet", "Not confirmed yet", "No logins yet" ])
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
