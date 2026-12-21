require "rails_helper"

RSpec.describe ReminderRecipientFilter do
  let(:event) { create(:event, cost_cents: 10_000) }

  def registration(first_name: "Jane", last_name: "Doe", **person_attrs)
    person = create(:person, first_name: first_name, last_name: last_name, **person_attrs)
    create(:event_registration, event: event, registrant: person)
  end

  def award_scholarship(reg, grant: nil, tasks_completed: false)
    scholarship = create(:scholarship, recipient: reg.registrant, grant: grant, tasks_completed: tasks_completed)
    create(:allocation, allocatable: reg, source: scholarship, amount: scholarship.amount_cents)
    scholarship
  end

  def matched(params, registrations)
    described_class.new(registrations, ActionController::Parameters.new(params)).matched_ids
  end

  describe "#filtering?" do
    it "is false with no filter params and true once any filter is set" do
      expect(described_class.new([], ActionController::Parameters.new({})).filtering?).to be(false)
      expect(described_class.new([], ActionController::Parameters.new(name: "x")).filtering?).to be(true)
    end
  end

  describe "#matched_ids" do
    it "matches everyone when no filters are applied" do
      regs = [ registration, registration(first_name: "Sam") ]
      expect(matched({}, regs)).to eq(regs.map(&:id).to_set)
    end

    it "filters by registrant name" do
      jane = registration(first_name: "Jane")
      sam = registration(first_name: "Samuel")
      expect(matched({ name: "jane" }, [ jane, sam ])).to eq([ jane.id ].to_set)
    end

    it "matches any of several names separated by --" do
      amy = registration(first_name: "Amy")
      aisha = registration(first_name: "Aisha")
      sam = registration(first_name: "Sam")
      expect(matched({ name: "amy--aisha" }, [ amy, aisha, sam ])).to eq([ amy.id, aisha.id ].to_set)
    end

    # The grammar every box shares: words AND inside an alternative, alternatives OR.
    it "makes every word match, in any order, and ORs across --" do
      amy = registration(first_name: "Amy", last_name: "Jones")
      mary = registration(first_name: "Mary", last_name: "Davis")
      mixed = registration(first_name: "Amy", last_name: "Davis")
      regs = [ amy, mary, mixed ]

      expect(matched({ name: "jones amy" }, regs)).to eq([ amy.id ].to_set)
      expect(matched({ name: "amy jones--mary davis" }, regs)).to eq([ amy.id, mary.id ].to_set)
    end

    it "preserves single hyphens inside a name term" do
      hyphen = registration(first_name: "Mary", last_name: "Jane-Wells")
      other = registration(first_name: "Sam")
      expect(matched({ name: "jane-wells" }, [ hyphen, other ])).to eq([ hyphen.id ].to_set)
    end

    it "matches any of several organization names separated by --" do
      hope = registration(first_name: "Hope").tap { |r| r.organizations << create(:organization, name: "Hope Center") }
      unity = registration(first_name: "Unity").tap { |r| r.organizations << create(:organization, name: "Unity House") }
      other = registration(first_name: "Sam").tap { |r| r.organizations << create(:organization, name: "Elsewhere") }
      expect(matched({ reg_org: "hope--unity" }, [ hope, unity, other ])).to eq([ hope.id, unity.id ].to_set)
    end

    it "filters by registration organization name" do
      reg = registration
      reg.organizations << create(:organization, name: "Hope Center")
      other = registration(first_name: "Sam")
      expect(matched({ reg_org: "hope" }, [ reg, other ])).to eq([ reg.id ].to_set)
    end

    it "filters by funder name of an associated grant" do
      funder = create(:organization, name: "Acme Foundation")
      grant = create(:grant, funder: funder)
      reg = registration
      award_scholarship(reg, grant: grant)
      ungranted = registration(first_name: "Sam")
      award_scholarship(ungranted) # scholarship with no grant
      expect(matched({ funder_name: "acme" }, [ reg, ungranted ])).to eq([ reg.id ].to_set)
    end

    it "filters by registration date range" do
      early = registration(first_name: "Early").tap { |r| r.update_column(:created_at, Time.zone.parse("2026-01-10")) }
      mid = registration(first_name: "Mid").tap { |r| r.update_column(:created_at, Time.zone.parse("2026-02-15")) }
      late = registration(first_name: "Late").tap { |r| r.update_column(:created_at, Time.zone.parse("2026-03-20")) }
      params = { registered_from: "2026-02-01", registered_to: "2026-02-28" }
      expect(matched(params, [ early, mid, late ])).to eq([ mid.id ].to_set)
    end

    it "filters by email address" do
      amy = registration(first_name: "Amy", email: "amy@example.com", user: nil)
      sam = registration(first_name: "Sam", email: "sam@example.com", user: nil)
      expect(matched({ email: "amy@example" }, [ amy, sam ])).to eq([ amy.id ].to_set)
    end

    it "matches any of several emails separated by --" do
      amy = registration(first_name: "Amy", email: "amy@example.com", user: nil)
      aisha = registration(first_name: "Aisha", email: "aisha@example.com", user: nil)
      sam = registration(first_name: "Sam", email: "sam@other.com", user: nil)
      expect(matched({ email: "amy@--aisha@" }, [ amy, aisha, sam ])).to eq([ amy.id, aisha.id ].to_set)
    end

    it "filters by work city, else the registrant's own, like the roster does" do
      works_there = registration
      organization = create(:organization)
      create(:address, addressable: organization, city: "Santa Monica")
      create(:affiliation, person: works_there.registrant, organization:)
      works_elsewhere = registration(first_name: "Sam")
      elsewhere = create(:organization)
      create(:address, addressable: elsewhere, city: "Portland")
      create(:affiliation, person: works_elsewhere.registrant, organization: elsewhere)
      create(:address, addressable: works_elsewhere.registrant, city: "Santa Monica")
      lives_there = registration(first_name: "Lia")
      create(:address, addressable: lives_there.registrant, city: "Santa Monica")

      expect(matched({ city: "santa" }, [ works_there, works_elsewhere, lives_there ])).to eq([ works_there.id, lives_there.id ].to_set)
      expect(EventRegistration.located_in(city: "santa")).to contain_exactly(works_there, lives_there)
    end

    # The City search and the State dropdown have to describe the same address, like
    # the roster — otherwise someone working in two states matches a city from one
    # and the state from the other.
    it "tests the city search and the state dropdown against the same address" do
      two_states = registration
      [ [ "Portland", "OR" ], [ "Seattle", "WA" ] ].each do |city, state|
        organization = create(:organization)
        create(:address, addressable: organization, city:, state:)
        create(:affiliation, person: two_states.registrant, organization:)
      end

      expect(matched({ city: "seattle", state: "WA" }, [ two_states ])).to eq([ two_states.id ].to_set)
      expect(matched({ city: "seattle", state: "OR" }, [ two_states ])).to be_empty
    end

    it "filters by registration comment text" do
      reg = registration
      create(:comment, :for_event_registration, commentable: reg, body: "Needs a payment plan")
      other = registration(first_name: "Sam")
      expect(matched({ comment: "payment plan" }, [ reg, other ])).to eq([ reg.id ].to_set)
    end

    context "payment status" do
      let!(:paid) { registration.tap { |r| create(:allocation, allocatable: r, amount: 10_000) } }
      let!(:due) { registration(first_name: "Due") }
      let!(:intends) { registration(first_name: "Intends").tap { |r| r.update!(intends_to_pay: true) } }

      it "filters paid registrants" do
        expect(matched({ payment_status: "paid" }, [ paid, due, intends ])).to eq([ paid.id ].to_set)
      end

      it "filters due registrants" do
        expect(matched({ payment_status: "unpaid" }, [ paid, due, intends ])).to eq([ due.id, intends.id ].to_set)
      end

      it "filters intends-to-pay registrants" do
        expect(matched({ payment_status: "intends_to_pay" }, [ paid, due, intends ])).to eq([ intends.id ].to_set)
      end
    end

    context "payment method" do
      let!(:card) { registration(first_name: "Card").tap { |r| r.update!(expected_payment_method: "Credit card (now)") } }
      let!(:check) { registration(first_name: "Check").tap { |r| r.update!(expected_payment_method: "Check") } }
      let!(:buddy) { registration(first_name: "Buddy").tap { |r| r.update!(someone_else_will_pay: true) } }

      it "filters by the expected payment method" do
        expect(matched({ payment_method: "Check" }, [ card, check, buddy ])).to eq([ check.id ].to_set)
      end

      it "filters buddy-system registrants via the sentinel value" do
        expect(matched({ payment_method: "someone_else_will_pay" }, [ card, check, buddy ])).to eq([ buddy.id ].to_set)
      end
    end

    # Shares the registrants-roster `scholarship` filter (yes/complete/incomplete).
    context "scholarship" do
      let!(:none) { registration.tap { |r| r.update!(scholarship_requested: true) } }
      let!(:allocated) { registration(first_name: "Alloc").tap { |r| award_scholarship(r) } }
      let!(:completed) { registration(first_name: "Done").tap { |r| award_scholarship(r, tasks_completed: true) } }

      it "filters all recipients" do
        expect(matched({ scholarship: "yes" }, [ none, allocated, completed ]))
          .to eq([ allocated.id, completed.id ].to_set)
      end

      it "filters tasks complete" do
        expect(matched({ scholarship: "complete" }, [ none, allocated, completed ]))
          .to eq([ completed.id ].to_set)
      end

      it "filters tasks not complete" do
        expect(matched({ scholarship: "incomplete" }, [ none, allocated, completed ]))
          .to eq([ allocated.id ].to_set)
      end
    end

    context "scholarship survey" do
      before do
        callout = event.registration_ticket_callouts.create!(builtin_key: "scholarship", title: "Scholarship", callout_type: "action")
        callout.registration_ticket_callout_forms.create!(form: create(:form, role: "recipient_survey"), display_from: 1.day.ago)
      end

      let!(:filled) { registration(first_name: "Filled").tap { |r| award_scholarship(r).update!(agreement_signed: true) && r.mark_post_survey_completed! } }
      let!(:outstanding) { registration(first_name: "Owes").tap { |r| award_scholarship(r).update!(agreement_signed: true) } }
      let!(:unsigned) { registration(first_name: "Unsigned").tap { |r| award_scholarship(r) } }

      it "filters recipients who filled out the survey" do
        expect(matched({ scholarship: "survey_done" }, [ filled, outstanding, unsigned ])).to eq([ filled.id ].to_set)
      end

      it "filters recipients whose open survey is not filled out" do
        expect(matched({ scholarship: "survey_not_done" }, [ filled, outstanding, unsigned ])).to eq([ outstanding.id ].to_set)
      end
    end

    context "account status" do
      let!(:no_account) { registration(first_name: "None", user: nil) }
      let!(:has_access) do
        registration(first_name: "Open").tap do |r|
          AccountRoles.grant!(r.registrant.user, :basic)
        end
      end
      let!(:invited) do
        registration(first_name: "Invited").tap do |r|
          r.registrant.user.update!(confirmed_at: nil)
          AccountRoles.grant!(r.registrant.user, :basic)
        end
      end
      let!(:no_access) do
        registration(first_name: "Locked", user: create(:user, :no_basic)).tap do |r|
          r.registrant.user.update!(confirmed_at: nil)
        end
      end
      let(:regs) { [ no_account, has_access, invited, no_access ] }

      it "filters no account" do
        expect(matched({ account_status: "none" }, regs)).to eq([ no_account.id ].to_set)
      end

      it "filters confirmed" do
        expect(matched({ account_status: "confirmed" }, regs)).to eq([ has_access.id ].to_set)
      end

      it "filters invited" do
        expect(matched({ account_status: "invited" }, regs)).to eq([ invited.id ].to_set)
      end

      it "filters not invited" do
        expect(matched({ account_status: "not_invited" }, regs)).to eq([ no_account.id, no_access.id ].to_set)
      end
    end

    context "CE status" do
      # Requested CE, supplied a license, and paid the CE balance in full.
      let!(:complete) do
        registration(first_name: "Complete").tap do |r|
          license = create(:professional_license, person: r.registrant, number: "ABC123")
          ce_reg = create(:continuing_education_registration, event_registration: r, professional_license: license, hours: 4)
          payment = create(:payment, amount_cents: ce_reg.cost_cents, amount_cents_remaining: ce_reg.cost_cents)
          create(:allocation, source: payment, allocatable: ce_reg, amount: ce_reg.cost_cents)
        end
      end
      # CE on a placeholder license, unpaid.
      let!(:missing) do
        registration(first_name: "Missing").tap do |r|
          license = create(:professional_license, :placeholder, person: r.registrant)
          create(:continuing_education_registration, event_registration: r, professional_license: license, hours: 4)
        end
      end
      # CE with a license on file but the balance unpaid.
      let!(:unpaid_known) do
        registration(first_name: "Unpaid").tap do |r|
          license = create(:professional_license, person: r.registrant, number: "XYZ789")
          create(:continuing_education_registration, event_registration: r, professional_license: license, hours: 4)
        end
      end
      # No CE registration at all.
      let!(:no_ce) { registration(first_name: "None") }
      let(:regs) { [ complete, missing, unpaid_known, no_ce ] }

      it "filters CE not yet paid" do
        expect(matched({ ce_status: "requested" }, regs)).to eq([ missing.id, unpaid_known.id ].to_set)
      end

      it "filters CE on a placeholder license" do
        expect(matched({ ce_status: "needs_license" }, regs)).to eq([ missing.id ].to_set)
      end

      it "filters CE paid (CE balance paid in full)" do
        expect(matched({ ce_status: "paid" }, regs)).to eq([ complete.id ].to_set)
      end
    end

    context "topic subscription" do
      let(:topic) { create(:topic_subscription_type) }
      let(:other_topic) { create(:topic_subscription_type) }
      let!(:subscribed) do
        registration(first_name: "Sub").tap { |r| create(:topic_subscription, person: r.registrant, topic_subscription_type: topic) }
      end
      let!(:other) do
        registration(first_name: "Other").tap { |r| create(:topic_subscription, person: r.registrant, topic_subscription_type: other_topic) }
      end
      let!(:none) { registration(first_name: "None") }

      it "filters registrants with an active subscription to the chosen topic" do
        expect(matched({ topic_subscription: topic.id }, [ subscribed, other, none ])).to eq([ subscribed.id ].to_set)
      end

      it "ignores unsubscribed subscriptions" do
        create(:topic_subscription, :unsubscribed, person: none.registrant, topic_subscription_type: topic)
        expect(matched({ topic_subscription: topic.id }, [ subscribed, other, none ])).to eq([ subscribed.id ].to_set)
      end

      it "matches a subscription to any of several chosen topics" do
        expect(matched({ topic_subscription: [ topic.id, other_topic.id ] }, [ subscribed, other, none ]))
          .to eq([ subscribed.id, other.id ].to_set)
      end
    end

    it "combines filters with AND" do
      funder = create(:organization, name: "Acme Foundation")
      grant = create(:grant, funder: funder)
      match = registration(first_name: "Jane", last_name: "Adams").tap { |r| award_scholarship(r, grant: grant) }
      name_only = registration(first_name: "Jane", last_name: "Brooks")
      funder_only = registration(first_name: "Sam", last_name: "Cole").tap { |r| award_scholarship(r, grant: grant) }
      expect(matched({ name: "jane", funder_name: "acme" }, [ match, name_only, funder_only ]))
        .to eq([ match.id ].to_set)
    end
  end
end
