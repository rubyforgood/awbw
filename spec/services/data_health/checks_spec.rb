require "rails_helper"

RSpec.describe DataHealth do
  describe ".find" do
    it "resolves a check by its key" do
      expect(described_class.find("legacy_organization_status_drift"))
        .to be_a(DataHealth::LegacyOrganizationStatusDrift)
    end

    it "is nil for an unknown key, so a bad param can't run anything" do
      expect(described_class.find("../../etc/passwd")).to be_nil
      expect(described_class.find("Affiliation")).to be_nil
    end
  end

  it "gives every check a distinct key" do
    keys = described_class.checks.map(&:key)

    expect(keys.uniq).to eq(keys)
  end

  it "pages every check's rows in a stable order" do
    described_class.checks.each do |check|
      expect(check.page(1).order_values).to be_present, "#{check.key} pages without an order"
    end
  end

  it "flags exactly the checks that count rows" do
    create(:story)

    described_class.checks.each do |check|
      expect(check.flagged?).to eq(check.any?), "#{check.key} flags #{check.flagged?} but counts #{check.count}"
    end
  end

  it "keeps every check's scope a relation, so counting doesn't load the table" do
    described_class.checks.each do |check|
      expect(check.scope).to be_a(ActiveRecord::Relation), "#{check.key} returned #{check.scope.class}"
    end
  end
end

RSpec.describe DataHealth::FacilitatorAffiliationsFromNonTrainings do
  let(:organization) { create(:organization) }
  let(:person) { create(:person) }

  def affiliation_from(facilitator_training:, type: "facilitator", title: nil)
    event = create(:event, :ended, facilitator_training: facilitator_training)
    registration = create(:event_registration, event: event, registrant: person, status: "attended")
    create(:affiliation, person: person, organization: organization, type: type, title: title,
                         start_date: 1.year.ago.to_date, event_registration: registration)
  end

  it "finds a facilitator affiliation minted by a non-training registration" do
    offender = affiliation_from(facilitator_training: false)

    expect(described_class.new.scope).to include(offender)
  end

  it "leaves one minted by a real training alone" do
    affiliation_from(facilitator_training: true)

    expect(described_class.new).not_to be_any
  end

  it "ignores job affiliations — only the facilitator title confers status" do
    affiliation_from(facilitator_training: false, type: "job", title: "Counselor")

    expect(described_class.new).not_to be_any
  end

  it "ignores hand-entered rows, which have no minting registration" do
    create(:affiliation, person: person, organization: organization,
                         type: "facilitator", start_date: 1.year.ago.to_date)

    expect(described_class.new).not_to be_any
  end

  it "deletes them and reports how many, keeping the org's status in step" do
    offender = affiliation_from(facilitator_training: false)
    check = described_class.new

    expect(check.repair!).to eq(1)
    expect(Affiliation.exists?(offender.id)).to be(false)
    expect(described_class.new).not_to be_any
  end
end

RSpec.describe DataHealth::MisalignedAffiliationProvenance do
  let(:organization) { create(:organization) }
  let(:other_organization) { create(:organization) }
  let(:person) { create(:person) }
  let(:registration) do
    create(:event_registration, event: create(:event, :ended, facilitator_training: true),
                                registrant: person, status: "attended")
  end

  it "finds a row whose minting registration is linked to a different organization" do
    create(:event_registration_organization, event_registration: registration, organization: other_organization)
    offender = create(:affiliation, person: person, organization: organization, type: "facilitator",
                                    start_date: 1.year.ago.to_date, event_registration: registration)

    expect(described_class.new.scope).to include(offender)
  end

  it "leaves a row whose registration is linked to its own organization" do
    create(:event_registration_organization, event_registration: registration, organization: organization)
    create(:affiliation, person: person, organization: organization, type: "facilitator",
                         start_date: 1.year.ago.to_date, event_registration: registration)

    expect(described_class.new).not_to be_any
  end

  it "ignores hand-entered rows — a missing link is not a stale one" do
    create(:affiliation, person: person, organization: organization,
                         type: "facilitator", start_date: 1.year.ago.to_date)

    expect(described_class.new).not_to be_any
  end

  it "reports only — the fix is made per row on the person or the registration" do
    expect(described_class.new).not_to be_repairable
  end
end

RSpec.describe DataHealth::LegacyRoleAffiliations do
  let(:person) { create(:person) }
  let(:organization) { create(:organization) }

  def affiliation(title, **attributes) = create(:affiliation, person:, organization:, title:, **attributes)

  it "lists affiliations titled with any old-app role, and reports only" do
    titled = %w[Leader liaison Assistant default].map { |title| affiliation(title, start_date: Date.new(2019, 1, title.length)) }
    affiliation(nil, type: "facilitator", start_date: Date.new(2019, 1, 1))
    affiliation("Program Director")

    expect(described_class.new.scope).to match_array(titled)
    expect(described_class.new).not_to be_repairable
  end

  it "labels each Facilitator row by how its stretch meets the Leader row's" do
    check = described_class.new
    leader = affiliation("Leader", start_date: Date.new(2019, 4, 1), end_date: Date.new(2025, 7, 1))
    same = affiliation(nil, type: "facilitator", start_date: Date.new(2019, 4, 1), end_date: Date.new(2025, 7, 1))
    earlier = affiliation(nil, type: "facilitator", start_date: Date.new(2010, 1, 1), end_date: Date.new(2012, 1, 1))

    expect(check.stretch_label(same, leader, same)).to eq("same dates")
    expect(check.stretch_label(earlier, leader, same)).to eq("a different stretch")
  end

  describe "#twin_for" do
    it "finds the Facilitator row with the same dates first" do
      affiliation(nil, type: "facilitator", start_date: Date.new(2015, 1, 1))
      same = affiliation(nil, type: "facilitator", start_date: Date.new(2019, 1, 1))
      leader = affiliation("Leader", start_date: Date.new(2019, 1, 1))

      expect(described_class.new.twin_for(leader)).to eq(same)
    end

    it "falls back to one overlapping with different dates, and is nil when none covers the stretch" do
      overlapping = affiliation(nil, type: "facilitator", start_date: Date.new(2018, 1, 1), end_date: Date.new(2022, 12, 31))
      leader = affiliation("Leader", start_date: Date.new(2019, 4, 1), end_date: Date.new(2025, 7, 1))
      later = affiliation("Leader", start_date: Date.new(2024, 1, 1), end_date: Date.new(2025, 1, 1))

      expect(described_class.new.twin_for(leader)).to eq(overlapping)
      expect(described_class.new.twin_for(later)).to be_nil
    end
  end
end

RSpec.describe DataHealth::LegacyOrganizationStatusDrift do
  let!(:active_status) { OrganizationStatus.find_or_create_by!(name: "Active") }
  let!(:inactive_status) { OrganizationStatus.find_or_create_by!(name: "Inactive") }

  it "finds an organization stored Active with no facilitator affiliation" do
    drifted = create(:organization, organization_status: active_status)

    expect(described_class.new.scope).to include(drifted)
  end

  it "leaves an organization whose stored status agrees with its affiliations" do
    organization = create(:organization, organization_status: active_status)
    create(:affiliation, organization: organization, type: "facilitator",
                         start_date: 1.year.ago.to_date)

    expect(described_class.new.scope).not_to include(organization.reload)
  end

  it "reports only — there is no stored value meaning 'never active'" do
    check = described_class.new

    expect(check).not_to be_repairable
    expect { check.repair! }.to raise_error(NotImplementedError)
  end
end

RSpec.describe DataHealth::PeopleWithSeveralLogins do
  it "finds a person carrying two logins and links to the users deduper" do
    person = create(:person)
    create(:user, person: person)
    check = described_class.new

    expect(check.scope).to contain_exactly(person)
    expect(check.describe(person)).to include("2 logins")
    expect(check.review_path).to eq(Rails.application.routes.url_helpers.dedupe_index_users_path)
  end

  it "leaves a person with one login alone" do
    create(:person)

    expect(described_class.new).not_to be_any
  end
end

RSpec.describe DataHealth::OverAllocatedRegistrations do
  let(:event) { create(:event, cost_cents: 1_000) }
  let(:registration) { create(:event_registration, event: event) }

  # Allocation validations cap the amount at the cost, so the overage is written past them.
  def allocate(allocatable, cents)
    create(:allocation, allocatable: allocatable, amount: 0).tap { |a| a.update_column(:amount, cents) }
  end

  it "finds a registration allocated beyond its event's cost" do
    allocate(registration, 1_500)

    check = described_class.new
    expect(check.scope).to contain_exactly(registration)
    expect(check.describe(check.page(1).first)).to include("over by $5")
  end

  it "finds a registration whose CE registration is over-allocated" do
    ce = create(:continuing_education_registration, event_registration: registration, cost_cents: 2_000)
    allocate(ce, 2_500)

    expect(described_class.new.scope).to contain_exactly(registration)
  end

  it "leaves a registration paid exactly in full alone" do
    allocate(registration, 1_000)

    expect(described_class.new).not_to be_any
  end
end

RSpec.describe DataHealth::PeopleWithSeveralPrimaries do
  let(:person) { create(:person) }

  it "finds a person with two primary sectors" do
    create(:sectorable_item, sectorable: person, is_primary: true)
    item = build(:sectorable_item, sectorable: person, is_primary: true)
    item.save(validate: false)

    check = described_class.new
    expect(check.scope).to contain_exactly(person)
    expect(check.describe(person)).to include("2 primary sectors")
  end

  it "finds a person with two primary age ranges" do
    age_range = CategoryType.find_or_create_by!(name: AgeGroupTaggable::AGE_RANGE_CATEGORY_TYPE)
    2.times do
      create(:categorizable_item, categorizable: person, is_primary: true,
                                  category: create(:category, category_type: age_range))
    end

    expect(described_class.new.describe(person)).to include("2 primary age ranges")
  end

  it "leaves one primary and several additional alone" do
    create(:sectorable_item, sectorable: person, is_primary: true)
    create(:sectorable_item, sectorable: person, is_primary: false)

    expect(described_class.new).not_to be_any
  end
end

RSpec.describe DataHealth::StoriesWithoutWorkshop do
  it "finds a story with no workshop linked" do
    story = create(:story, workshop: nil, external_workshop_title: nil)

    expect(described_class.new.describe(story)).to include("no workshop linked")
    expect(described_class.new.scope).to include(story)
  end

  [ "Adult Windows Workshop", "Children Windows Workshop", "Children's Windows Workshop",
    "Childrens Windows Workshop", "children’s windows workshop" ].each do |placeholder|
    it "finds a story linked only to #{placeholder.inspect}" do
      story = create(:story, workshop: create(:workshop, title: placeholder))

      expect(described_class.new.scope).to include(story)
    end
  end

  it "leaves a story linked to a specific workshop alone, even alongside a placeholder" do
    story = create(:story, workshop: create(:workshop, title: "Anger Volcano"))
    create(:story_workshop, story: story, workshop: create(:workshop, title: "Adult Windows Workshop"))

    expect(described_class.new.scope).not_to include(story)
  end
end

RSpec.describe DataHealth::UnresolvedResourceAgencies do
  let!(:unknown) { OrganizationStatus.find_or_create_by!(name: "Unknown") }

  it "links a resource to the organization its agency names" do
    organization = create(:organization, name: "Lake Family Center")
    resource = create(:resource, agency: "lake family center ")

    expect(described_class.new.scope).to include(resource)
    expect(described_class.new.repair!).to eq(1)
    expect(resource.reload.organization).to eq(organization)
    expect(described_class.new).not_to be_any
  end

  it "creates the organization once when several resources share an unknown name" do
    first = create(:resource, agency: "Brand New Agency")
    second = create(:resource, agency: "brand new agency")

    expect { described_class.new.repair! }.to change(Organization, :count).by(1)
    expect(first.reload.organization).to eq(second.reload.organization)
  end

  it "can't repair without the Unknown status to give new organizations" do
    unknown.destroy

    expect(described_class.new).not_to be_repairable
  end
end

RSpec.describe DataHealth::StuckNotifications do
  def stuck(**attrs)
    create(:notification, kind: "event_registration_confirmation", created_at: 2.hours.ago, **attrs)
  end

  it "finds a portal email pending past the grace period" do
    notification = stuck

    expect(described_class.new.scope).to include(notification)
  end

  it "leaves one that has since been resent" do
    original = stuck
    create(:notification, parent_notification: original, root_notification: original)

    expect(described_class.new.scope).not_to include(original)
  end

  it "counts old-system undelivered emails separately, linked to the Archived filter" do
    old = create(:notification, kind: "event_registration_confirmation", created_at: Date.new(2025, 6, 1))
    check = described_class.new

    expect(check.scope).not_to include(old)
    expect(check.aside.count).to eq(1)
    expect(check.aside.path).to eq("/notifications?delivery_status=archived")
  end

  it "leaves delivered, failed, fresh, and Devise emails alone" do
    delivered = stuck(delivered_at: 1.hour.ago)
    failed = stuck(error_at: 1.hour.ago)
    fresh = create(:notification, kind: "event_registration_confirmation")
    devise = stuck(kind: "reset_password")

    expect(described_class.new.scope).not_to include(delivered, failed, fresh, devise)
  end
end

RSpec.describe DataHealth::UnansweredContactMessages do
  it "finds an incoming message since launch nobody marked responded" do
    message = create(:notification, :incoming, kind: "contact_us_fyi", responded: false)

    expect(described_class.new.scope).to include(message)
  end

  it "leaves answered messages and outgoing email alone" do
    answered = create(:notification, :incoming, kind: "contact_us_fyi", responded: true)
    outgoing = create(:notification, kind: "event_registration_confirmation")

    expect(described_class.new.scope).not_to include(answered, outgoing)
  end

  it "counts old-system ones separately, linked to the matching index filter" do
    old = create(:notification, :incoming, kind: "contact_us_fyi", responded: false, created_at: Date.new(2025, 6, 1))
    check = described_class.new

    expect(check.scope).not_to include(old)
    expect(check.aside.count).to eq(1)
    expect(check.aside.path).to eq("/notifications?responded_status=no&to=2025-12-31")
  end
end

RSpec.describe DataHealth::PendingOtherResponses do
  it "finds pending answers and deep-links each to its group on the review page" do
    response = create(:other_response, text: "Equine therapy")
    check = described_class.new

    expect(check.scope).to contain_exactly(response)
    expect(check.describe(response)).to include("“Equine therapy” — sector for")
    expect(check.path_for(response)).to eq("/other_responses?status=pending##{response.review_anchor}")
  end

  it "leaves kept, dismissed, and promoted answers alone" do
    create(:other_response, :kept)
    create(:other_response, :dismissed)
    create(:other_response, :promoted)

    expect(described_class.new).not_to be_any
  end
end

RSpec.describe DataHealth::UnconfiguredAppSettings do
  let(:organization) { create(:organization, tax_id: "00-0000000") }

  def address_for(owner) = create(:address, addressable: owner)

  def mailbox_addresses = Setting::MAILBOX_NAMES.keys.index_with { |mailbox| "#{mailbox.to_s.dasherize}@example.test" }

  def configured_setting(**attributes)
    Setting.create!(organization: organization,
                    return_address: address_for(organization),
                    remittance_address: address_for(organization),
                    external_payer_person: create(:person),
                    **mailbox_addresses, **attributes)
  end

  it "flags a deployment with no settings row at all" do
    check = described_class.new

    expect(check.count).to eq(1)
    expect(check.explanation).to include("Not chosen: the organization this portal runs as")
    expect(check.review_path).to eq("/admin/settings")
  end

  it "names only what is still unset" do
    configured_setting(remittance_address: nil)

    expect(described_class.new.explanation)
      .to end_with("Not chosen: a remittance address for checks.")
  end

  it "counts a missing tax ID, which the invoice header prints" do
    untaxed = create(:organization, tax_id: nil)
    configured_setting(organization: untaxed)

    expect(described_class.new.explanation).to end_with("Not chosen: a tax ID on #{untaxed.name}.")
  end

  it "stays quiet once an admin has chosen them" do
    configured_setting

    check = described_class.new

    expect(check).not_to be_any
    expect(check.explanation).not_to include("Not chosen")
  end

  it "counts an unset External payer, whose fallback isn't locked" do
    configured_setting(external_payer_person: nil)

    expect(described_class.new.explanation).to end_with("Not chosen: the External payer default person.")
  end

  it "counts a mailbox with neither a record nor an address" do
    configured_setting(no_reply_email: nil)

    expect(described_class.new.explanation).to end_with("Not chosen: a record or address for the No-reply mailbox.")
  end

  it "accepts a record in place of a mailbox address" do
    configured_setting(no_reply_email: nil, no_reply_email_person: create(:person))

    expect(described_class.new).not_to be_any
  end

  it "leaves an unset Trainings mailbox alone, since it uses the Programs one" do
    configured_setting(trainings_email: nil)

    expect(described_class.new).not_to be_any
  end

  context "when the portal issues CE credit" do
    let!(:ce_registration) { create(:continuing_education_registration) }

    it "counts a missing CE signatory, which certificates print" do
      configured_setting

      expect(described_class.new.explanation).to end_with("Not chosen: who signs CE certificates.")
    end

    it "stays quiet once someone is named" do
      configured_setting(ce_administrator: create(:person))

      expect(described_class.new).not_to be_any
    end
  end
end

RSpec.describe DataHealth::Worklists do
  it "counts possible duplicates per type, with a link to each dedupe page" do
    create_list(:workshop, 2, title: "Anger Volcano")

    workshops = described_class.new.duplicates.find { |entry| entry.label == "Workshops" }

    expect(workshops.count).to eq(1)
    expect(workshops.path).to eq(Rails.application.routes.url_helpers.dedupe_index_workshops_path)
  end

  it "links each author credit count to its own section" do
    legacy = described_class.new.author_credit.find { |entry| entry.label == "Legacy name" }

    expect(legacy.path).to eq("/author_credit_divergences?section=legacy#section-legacy")
  end
end

RSpec.describe DataHealth, ".grouped_checks" do
  it "puts every check under exactly one heading" do
    grouped = described_class.grouped_checks.values.flatten.map(&:key)

    expect(grouped).to match_array(described_class.checks.map(&:key))
    expect(grouped.uniq).to eq(grouped)
  end
end

RSpec.describe DataHealth::MembershipReconciliation do
  it "lists an invoice with an unresolved attempt and links to its reconcile page" do
    person = create(:person)
    membership = create(:membership, person:)
    invoice = create(:membership_invoice, membership:)
    invoice.charge_attempts.create!(attempt_number: 1, status: "unknown",
      amount_cents: 1_000, attempted_at: 1.hour.ago)

    check = described_class.new

    expect(check.scope).to contain_exactly(invoice)
    expect(check.describe(invoice)).to include("1 unresolved attempt")
    expect(check.path_for(invoice)).to eq(
      Rails.application.routes.url_helpers.membership_invoice_reconciliation_path(
        invoice, return_to: "data_health"
      )
    )
  end

  it "lists a stale checkout session" do
    invoice = create(:membership_invoice)
    invoice.update_columns(checkout_session_id: "cs_test", payment_in_progress_at: 2.hours.ago)

    check = described_class.new

    expect(check.scope).to contain_exactly(invoice)
    expect(check.describe(invoice)).to include("checkout session")
  end

  it "lists an unpaid invoice with a portal-originated unallocated payment" do
    invoice = create(:membership_invoice, cost_cents: 1_000)
    payment = create(:external_processor_payment, person: invoice.person,
      amount_cents: 1_000, amount_cents_remaining: 1_000,
      metadata: { "membership_invoice_id" => invoice.id })

    check = described_class.new

    expect(check.scope).to include(invoice)

    payment.update!(reconciliation_acknowledged_at: Time.current)
    expect(check.scope).not_to include(invoice)
  end

  it "leaves a clean invoice alone" do
    create(:membership_invoice)

    expect(described_class.new).not_to be_any
  end
end

RSpec.describe DataHealth::MembershipCredits do
  it "lists a portal-originated credit on a paid invoice" do
    person = create(:person)
    membership = create(:membership, person:)
    invoice = create(:membership_invoice, membership:, cost_cents: 1_000)
    paid = create(:payment, person:, amount_cents: 1_000)
    create(:allocation, source: paid, allocatable: invoice, amount: 1_000)
    payment = create(:external_processor_payment, person:, amount_cents: 1_000,
      amount_cents_remaining: 1_000, metadata: { "membership_invoice_id" => invoice.id })

    check = described_class.new

    expect(check.scope).to contain_exactly(payment)
    expect(check.describe(payment)).to include("credit")
    expect(check.path_for(payment)).to eq(Rails.application.routes.url_helpers.payment_path(payment))
  end

  it "includes a missing linked invoice and excludes external or acknowledged payments" do
    person = create(:person)
    missing = create(:external_processor_payment, person:, amount_cents: 1_000,
      amount_cents_remaining: 1_000, metadata: { "membership_invoice_id" => 999_999 })
    create(:external_processor_payment, person:, amount_cents_remaining: 1_000)
    create(:external_processor_payment, person:, amount_cents_remaining: 1_000,
      metadata: { "membership_invoice_id" => 999_998 },
      reconciliation_acknowledged_at: Time.current)

    expect(described_class.new.scope).to contain_exactly(missing)
  end
end
