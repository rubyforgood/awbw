require "rails_helper"

RSpec.describe OrganizationDecorator do
  describe ".organization_type_options" do
    it "labels Other to point at the box below while keeping its stored value" do
      expect(described_class.organization_type_options.last).to eq([ "Other (specify below)", Organization::ORGANIZATION_TYPE_OTHER ])
      expect(described_class.organization_type_options.map(&:last)).to eq(Organization::ORGANIZATION_TYPES)
    end
  end

  describe "#organization_type_caption" do
    it "shows the type, adding School when flagged" do
      expect(build(:organization, organization_type: "For-profit").decorate.organization_type_caption).to eq("For-profit")
      expect(build(:organization, organization_type: "For-profit", school: true).decorate.organization_type_caption).to eq("For-profit · School")
      expect(build(:organization, organization_type: nil, school: true).decorate.organization_type_caption).to eq("School")
    end

    it "shows an Other type's description, and nothing when there's no type" do
      expect(build(:organization, organization_type: "Other", organization_type_other: "Grassroots").decorate.organization_type_caption).to eq("Grassroots")
      expect(build(:organization, organization_type: nil).decorate.organization_type_caption).to be_nil
    end
  end

  describe "#address_phones" do
    it "numbers each phone by its address's position, skipping addresses without one" do
      organization = create(:organization)
      create(:address, addressable: organization, phone: "123-123-1234")
      create(:address, addressable: organization, phone: nil)
      create(:address, addressable: organization, phone: "123-332-1234")

      expect(organization.reload.decorate.address_phones).to eq([ [ 1, "123-123-1234" ], [ 3, "123-332-1234" ] ])
    end
  end

  describe "#active_affiliations_by_facilitator" do
    let(:organization) { create(:organization) }
    let(:facilitator) { create(:person, first_name: "Zoe") }
    let(:earlier) { create(:person, first_name: "Abe") }

    it "groups each active facilitator's active titles, sorted by name, leaving out everyone else" do
      facilitation = create(:affiliation, :facilitator, organization: organization, person: facilitator)
      director = create(:affiliation, organization: organization, person: facilitator, title: "Director")
      create(:affiliation, organization: organization, person: facilitator, title: "Counselor", end_date: 1.month.ago)
      create(:affiliation, :facilitator, organization: organization, person: earlier)
      create(:affiliation, organization: organization, title: "Board Member")
      create(:affiliation, organization: organization, end_date: 1.month.ago)

      grouped = organization.reload.decorate.active_affiliations_by_facilitator

      expect(grouped.keys).to eq([ earlier, facilitator ])
      expect(grouped[facilitator]).to contain_exactly(facilitation, director)
    end
  end

  describe "#connected_since_display" do
    let(:organization) { create(:organization) }

    it "is blank when no connected date is recorded" do
      organization.update_column(:start_date, nil)
      organization.update_column(:connected_on, nil)
      expect(organization.decorate.connected_since_display).to eq("")
    end

    it "shows the connected date over an earlier affiliation start" do
      organization.update_column(:connected_on, Date.new(2015, 3, 9))
      create(:affiliation, organization: organization, start_date: Date.new(2010, 1, 1))
      expect(organization.reload.decorate.connected_since_display).to eq("Mar 2015")
    end

    it "does not derive the connected date from an affiliation" do
      organization.update_column(:connected_on, nil)
      create(:affiliation, organization: organization, start_date: Date.new(2013, 1, 1))
      create(:affiliation, organization: organization, start_date: Date.new(2010, 6, 1))
      expect(organization.reload.decorate.connected_since_display).to eq("")
    end

    it "does not derive the connected date from the org start_date" do
      organization.update_column(:start_date, Date.new(2015, 3, 1))
      organization.update_column(:connected_on, nil)
      expect(organization.decorate.connected_since_display).to eq("")
    end
  end

  describe "#badges" do
    it "dates the organization's tenure from its connected date" do
      organization = create(:organization, connected_on: 12.years.ago.to_date)
      create(:affiliation, organization: organization, start_date: 1.year.ago.to_date)
      expect(organization.reload.decorate.badges.pluck(:label)).to include("Legacy Organization (10+ years)")
    end

    it "credits the organization as a workshop author only once a workshop is published" do
      organization = create(:organization)
      workshop = create(:workshop, :unpublished, organization: organization)
      expect(organization.decorate.badges.pluck(:label)).not_to include("Workshop Author")

      workshop.update!(published: true)
      expect(organization.decorate.badges.pluck(:label)).to include("Workshop Author")
    end
  end

  describe "#program_since_display" do
    let(:organization) { create(:organization) }

    it "is blank when the org has never had a facilitator affiliation" do
      create(:affiliation, organization: organization, person: create(:person), title: "Volunteer", start_date: Date.new(2010, 1, 1))
      expect(organization.reload.decorate.program_since_display).to eq("")
    end

    it "shows merged facilitator-affiliation periods, ignoring non-facilitator ones" do
      create(:affiliation, organization: organization, person: create(:person), type: "facilitator", start_date: Date.new(2015, 1, 1), end_date: Date.new(2018, 6, 1))
      create(:affiliation, organization: organization, person: create(:person), title: "Volunteer", start_date: Date.new(2005, 1, 1), end_date: nil)
      create(:affiliation, organization: organization, person: create(:person), type: "facilitator", start_date: Date.new(2024, 2, 1), end_date: nil)
      expect(organization.reload.decorate.program_since_display).to eq("Jan 2015 – Jun 2018, Feb 2024")
    end

    it "ignores a zero-length row, which records no facilitation (ADR-0001 D8a)" do
      create(:affiliation, organization: organization, person: create(:person), type: "facilitator",
                           start_date: Date.new(2026, 8, 1), end_date: Date.new(2026, 8, 1), inactive: true)
      expect(organization.reload.decorate.program_since_display).to eq("")
    end
  end

  describe "#connected_since_note" do
    let(:organization) { create(:organization, connected_on: Date.new(2015, 3, 9)) }

    it "names the connected date when it differs from the facilitator start" do
      create(:affiliation, :facilitator, organization:, start_date: Date.new(2018, 6, 1))

      expect(organization.reload.decorate.connected_since_note).to eq("Connected since Mar 2015")
    end

    it "is nil when the org connected the month its facilitators started" do
      create(:affiliation, :facilitator, organization:, start_date: Date.new(2015, 3, 20))

      expect(organization.reload.decorate.connected_since_note).to be_nil
    end

    it "names the connected date for an org that never had facilitators" do
      expect(organization.decorate.connected_since_note).to eq("Connected since Mar 2015")
    end

    it "is nil when no connected date is recorded" do
      organization.update_column(:connected_on, nil)

      expect(organization.decorate.connected_since_note).to be_nil
    end
  end

  describe "#affiliated_since_note" do
    let(:organization) { create(:organization) }

    it "surfaces the affiliation start when it differs from the facilitator start" do
      create(:affiliation, organization: organization, person: create(:person), title: "Volunteer", start_date: Date.new(2010, 3, 1))
      create(:affiliation, organization: organization, person: create(:person), type: "facilitator", start_date: Date.new(2015, 8, 1))

      expect(organization.reload.decorate.affiliated_since_note).to eq("Affiliated since Mar 2010")
    end

    it "is nil when the affiliation and facilitator starts share a month and year" do
      create(:affiliation, organization: organization, person: create(:person), type: "facilitator", start_date: Date.new(2015, 8, 1))

      expect(organization.reload.decorate.affiliated_since_note).to be_nil
    end

    it "is nil when there is no affiliation start date" do
      create(:affiliation, organization: organization, person: create(:person), type: "facilitator", start_date: nil)

      expect(organization.reload.decorate.affiliated_since_note).to be_nil
    end
  end

  describe "#organization_status_label" do
    # Every stored status reads "Never active" here: with no facilitator affiliation
    # there is no program, whatever the legacy column says.
    OrganizationStatus::ORGANIZATION_STATUSES.each do |stored|
      it "ignores stored '#{stored}' and reads 'Never active' without facilitator affiliations" do
        org = create(:organization, organization_status: OrganizationStatus.find_or_create_by!(name: stored))
        expect(org.decorate.organization_status_label).to eq("Never active")
      end
    end

    it "renders a missing status as 'Never active'" do
      org = create(:organization)
      org.update_columns(organization_status_id: nil)
      expect(org.decorate.organization_status_label).to eq("Never active")
    end
  end

  describe "#organization_status_bucket (facilitator affiliations only)" do
    it "is :active for an active facilitator affiliation even when stored status is Suspended" do
      org = create(:organization, organization_status: OrganizationStatus.find_or_create_by!(name: "Suspended"))
      create(:affiliation, organization: org, person: create(:person), type: "facilitator", start_date: 1.year.ago, end_date: nil)
      expect(org.reload.decorate.organization_status_bucket).to eq(:active)
    end

    it "is :formerly_active for only-lapsed facilitator affiliations even when stored status is Active" do
      org = create(:organization, organization_status: OrganizationStatus.find_or_create_by!(name: "Active"))
      create(:affiliation, organization: org, person: create(:person), type: "facilitator", start_date: 3.years.ago, end_date: 1.year.ago)
      expect(org.reload.decorate.organization_status_bucket).to eq(:formerly_active)
    end

    it "is :never_active when a stored 'Active' org has only non-facilitator affiliations" do
      org = create(:organization, organization_status: OrganizationStatus.find_or_create_by!(name: "Active"))
      create(:affiliation, organization: org, person: create(:person), title: "Volunteer", start_date: 1.year.ago, end_date: nil)
      expect(org.reload.decorate.organization_status_bucket).to eq(:never_active)
    end

    it "is :upcoming when its only facilitator affiliation has not started yet (future start)" do
      org = create(:organization, organization_status: OrganizationStatus.find_or_create_by!(name: "Active"))
      create(:affiliation, organization: org, person: create(:person), type: "facilitator", start_date: 1.month.from_now, end_date: nil)
      expect(org.reload.decorate.organization_status_bucket).to eq(:upcoming)
      expect(org.reload.decorate.organization_status_label(admin: true)).to eq("Upcoming")
    end

    it "prefers :active over :upcoming when a facilitator is active and another is upcoming" do
      org = create(:organization, organization_status: OrganizationStatus.find_or_create_by!(name: "Active"))
      person = create(:person)
      create(:affiliation, organization: org, person: person, type: "facilitator", start_date: 1.year.ago, end_date: nil)
      create(:affiliation, organization: org, person: create(:person), type: "facilitator", start_date: 1.month.from_now, end_date: nil)
      expect(org.reload.decorate.organization_status_bucket).to eq(:active)
    end

    it "prefers :upcoming over :formerly_active when a lapsed facilitator has a new upcoming term" do
      org = create(:organization, organization_status: OrganizationStatus.find_or_create_by!(name: "Active"))
      person = create(:person)
      create(:affiliation, organization: org, person: person, type: "facilitator", start_date: 3.years.ago, end_date: 1.year.ago)
      create(:affiliation, organization: org, person: create(:person), type: "facilitator", start_date: 1.month.from_now, end_date: nil)
      expect(org.reload.decorate.organization_status_bucket).to eq(:upcoming)
    end

    it "is :never_active when the only facilitator row is a no-show's zero-length stub" do
      # Same rule as the anchored verdict: start == end is no facilitation, so the
      # org never became active (ADR-0001 D8a).
      org = create(:organization)
      create(:affiliation, organization: org, person: create(:person), type: "facilitator",
                           start_date: Date.new(2026, 8, 1), end_date: Date.new(2026, 8, 1), inactive: true)

      expect(org.reload.decorate.organization_status_bucket).to eq(:never_active)
      expect(Organization.program_status(:never_active)).to include(org)
      expect(Organization.program_status(:formerly_active)).not_to include(org)
    end
  end

  describe "who sees the Upcoming chip" do
    let(:org) do
      organization = create(:organization, organization_status: OrganizationStatus.find_or_create_by!(name: "Pending"))
      create(:affiliation, organization: organization, person: create(:person), type: "facilitator",
                           start_date: 1.month.from_now, end_date: nil)
      organization.reload.decorate
    end

    it "shows admins the Upcoming label and its blue theme" do
      expect(org.organization_status_label(admin: true)).to eq("Upcoming")
      expect(org.organization_status_classes(admin: true)).to include("blue")
    end

    it "shows everyone else plain Inactive, coloured like Never active" do
      expect(org.organization_status_label).to eq("Inactive")
      expect(org.organization_status_classes).to eq(described_class.status_classes_for_bucket(:never_active))
    end

    it "leaves the other buckets alone for both audiences" do
      active = create(:organization)
      create(:affiliation, organization: active, person: create(:person), type: "facilitator", start_date: 1.year.ago)

      expect(active.reload.decorate.organization_status_label).to eq("Active")
      expect(active.decorate.organization_status_label(admin: true)).to eq("Active")
    end

    # The edit form is admin-or-owner, so its live-updating chip has to collapse
    # Upcoming for a non-admin owner exactly the way the server render does.
    it "collapses Upcoming in the styles the edit form hands to Stimulus" do
      expect(described_class.status_bucket_styles(admin: true)[:upcoming][:label]).to eq("Upcoming")

      public_styles = described_class.status_bucket_styles
      expect(public_styles[:upcoming][:label]).to eq("Inactive")
      expect(public_styles[:upcoming][:classes]).to eq(public_styles[:never_active][:classes])
    end
  end

  describe "#legacy_status_mismatch?" do
    it "is true when the stored status outranks the affiliations" do
      org = create(:organization, organization_status: OrganizationStatus.find_or_create_by!(name: "Active"))
      create(:affiliation, organization: org, person: create(:person), type: "facilitator", start_date: 3.years.ago, end_date: 1.year.ago)
      expect(org.reload.decorate).to be_legacy_status_mismatch
    end

    it "is true for a stored 'Active' org that has never had a facilitator affiliation" do
      org = create(:organization, organization_status: OrganizationStatus.find_or_create_by!(name: "Active"))
      expect(org.decorate).to be_legacy_status_mismatch
    end

    it "is false when the stored status buckets the same way as the affiliations" do
      org = create(:organization, organization_status: OrganizationStatus.find_or_create_by!(name: "Reinstate"))
      create(:affiliation, organization: org, person: create(:person), type: "facilitator", start_date: 1.year.ago, end_date: nil)
      expect(org.reload.decorate).not_to be_legacy_status_mismatch
    end

    it "is false for a stored 'Pending' org with no facilitator affiliations" do
      org = create(:organization, organization_status: OrganizationStatus.find_or_create_by!(name: "Pending"))
      expect(org.decorate).not_to be_legacy_status_mismatch
    end

    # The affiliation save callback only reaches the stored status when the
    # "Inactive" status row exists, so seed it or these pass vacuously.
    it "is false for a stored 'Pending' org whose only facilitator is upcoming" do
      OrganizationStatus.find_or_create_by!(name: "Inactive")
      org = create(:organization, organization_status: OrganizationStatus.find_or_create_by!(name: "Pending"))
      create(:affiliation, organization: org, person: create(:person), type: "facilitator", start_date: 1.month.from_now, end_date: nil)
      expect(org.reload.organization_status.name).to eq("Pending")
      expect(org.decorate).not_to be_legacy_status_mismatch
    end

    it "is true for a stored 'Active' org whose only facilitator is upcoming" do
      OrganizationStatus.find_or_create_by!(name: "Inactive")
      org = create(:organization, organization_status: OrganizationStatus.find_or_create_by!(name: "Active"))
      create(:affiliation, organization: org, person: create(:person), type: "facilitator", start_date: 1.month.from_now, end_date: nil)
      expect(org.reload.decorate).to be_legacy_status_mismatch
    end
  end

  describe "#organization_status_chip" do
    it "renders a pill with the bucketed label and its status color" do
      org = create(:organization)
      create(:affiliation, organization: org, person: create(:person), type: "facilitator", start_date: 3.years.ago, end_date: 1.year.ago)
      chip = org.reload.decorate.organization_status_chip
      expect(Capybara.string(chip)).to have_css("span", text: "Formerly active")
      expect(chip).to include("orange")
    end
  end

  describe "#program_since_chip" do
    it "shows the years in the org's status colour (Active → green)" do
      org = create(:organization)
      create(:affiliation, organization: org, person: create(:person), type: "facilitator", start_date: 1.year.ago, end_date: nil)
      chip = org.reload.decorate.program_since_chip("2021")
      expect(Capybara.string(chip)).to have_css("span", text: "2021")
      expect(chip).to include("green")
    end

    it "falls back to the status label (orange) when there are no facilitator years" do
      org = create(:organization)
      create(:affiliation, organization: org, person: create(:person), type: "facilitator", start_date: 3.years.ago, end_date: 1.year.ago)
      chip = org.reload.decorate.program_since_chip("")
      expect(Capybara.string(chip)).to have_css("span", text: "Formerly active")
      expect(chip).to include("orange")
    end
  end

  describe ".program_status_classes" do
    it "maps each status to its pill classes, accepting symbols or model strings" do
      expect(described_class.program_status_classes(:new)).to include("indigo")
      expect(described_class.program_status_classes(:ongoing)).to include("blue")
      expect(described_class.program_status_classes(:reinstated)).to include("purple")
      # Tolerates either spelling of the word, however a caller phrases it.
      expect(described_class.program_status_classes("Reinstate")).to include("purple")
    end

    it "uses purple, not amber, for reinstated" do
      classes = described_class.program_status_classes(:reinstated)
      expect(classes).to include("purple")
      expect(classes).not_to include("amber")
    end

    it "is nil for a blank or unknown status" do
      expect(described_class.program_status_classes(nil)).to be_nil
      expect(described_class.program_status_classes(:bogus)).to be_nil
    end
  end

  describe "#program_status_badge" do
    let(:organization) { create(:organization) }

    it "renders a single-letter badge with the full label as a tooltip" do
      badge = Capybara.string(organization.decorate.program_status_badge(:ongoing))
      expect(badge).to have_css("span[title='Ongoing']", text: "O")
    end

    it "defaults to the organization's own year-anchored program status" do
      create(:affiliation, organization: organization, person: create(:person), type: "facilitator",
                           start_date: 3.years.ago.to_date)

      badge = Capybara.string(organization.reload.decorate.program_status_badge)
      expect(badge).to have_css("span[title^='Ongoing']", text: "O")
    end

    it "is nil for a blank status" do
      expect(organization.decorate.program_status_badge(nil)).to be_nil
    end
  end

  describe "#high_profile_icon" do
    it "renders a starred marker with a tooltip when the org is high-profile" do
      organization = create(:organization, high_profile: true)
      icon = Capybara.string(organization.decorate.high_profile_icon)
      expect(icon).to have_css("i.fa-gem[title='High-profile organization']")
    end

    it "is nil for an ordinary organization" do
      organization = create(:organization, high_profile: false)
      expect(organization.decorate.high_profile_icon).to be_nil
    end
  end

  describe "#facilitator_status_as_of" do
    let(:organization) { create(:organization) }
    let(:person) { create(:person) }
    let(:reference) { Date.new(2026, 6, 1) }

    it "is :new when there are no facilitator affiliations starting before the date" do
      expect(organization.decorate.facilitator_status_as_of(reference).status).to eq(:new)
    end

    it "ignores facilitator affiliations that start on or after the date" do
      create(:affiliation, organization: organization, person: person, type: "facilitator", start_date: reference)
      expect(organization.reload.decorate.facilitator_status_as_of(reference).status).to eq(:new)
    end

    it "is :ongoing when an earlier facilitator affiliation is still active on the date" do
      create(:affiliation, organization: organization, person: person, type: "facilitator", start_date: reference - 1.year, end_date: nil)
      expect(organization.reload.decorate.facilitator_status_as_of(reference).status).to eq(:ongoing)
    end

    it "is :reinstated when earlier facilitator affiliations all ended before the date" do
      create(:affiliation, organization: organization, person: person, type: "facilitator", start_date: reference - 2.years, end_date: reference - 1.year)
      expect(organization.reload.decorate.facilitator_status_as_of(reference).status).to eq(:reinstated)
    end

    it "ignores non-facilitator affiliations" do
      create(:affiliation, organization: organization, person: person, title: "Volunteer", start_date: reference - 1.year, end_date: nil)
      expect(organization.reload.decorate.facilitator_status_as_of(reference).status).to eq(:new)
    end
  end

  describe "#organization_type_option" do
    it "returns a recognized type unchanged" do
      organization = create(:organization, organization_type: "For-profit")
      expect(organization.decorate.organization_type_option).to eq("For-profit")
    end

    it "folds a legacy 'Other' label into the catch-all 'Other'" do
      organization = create(:organization, organization_type: "Other (please specify below)")
      expect(organization.decorate.organization_type_option).to eq("Other")
    end

    it "leaves a blank value blank" do
      organization = create(:organization, organization_type: "")
      expect(organization.decorate.organization_type_option).to eq("")
    end
  end
end
