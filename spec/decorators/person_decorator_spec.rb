require "rails_helper"

RSpec.describe PersonDecorator do
  describe "#address_phones" do
    it "numbers address phones by position, leaving out ones already listed as phones" do
      person = create(:person)
      create(:address, addressable: person, phone: "(123) 123-1234")
      create(:address, addressable: person, phone: "123-332-1234")
      create(:contact_method, contactable: person, value: "123.123.1234")

      expect(person.reload.decorate.address_phones).to eq([ [ 2, "123-332-1234" ] ])
    end
  end

  describe "#work_address_phones" do
    it "pairs each linked work address phone with its organization, leaving out ones already listed" do
      person = create(:person)
      sunrise = create(:organization, name: "Sunrise Center")
      harbor = create(:organization, name: "Harbor House")
      create(:affiliation, person: person, organization: sunrise,
                           organization_address: create(:address, addressable: sunrise, phone: "123-123-1444"))
      create(:affiliation, person: person, organization: harbor,
                           organization_address: create(:address, addressable: harbor, phone: "123-123-1233"))
      create(:contact_method, contactable: person, value: "(123) 123-1233")

      expect(person.decorate.work_address_phones).to eq([ [ "Sunrise Center", "123-123-1444" ] ])
    end
  end

  describe "#work_address_affiliations" do
    it "lists active affiliations linked to an org address, once per address" do
      person = create(:person)
      organization = create(:organization)
      address = create(:address, addressable: organization)
      linked = create(:affiliation, person: person, organization: organization, organization_address: address)
      create(:affiliation, person: person, organization: organization, organization_address: address, title: "Director")
      create(:affiliation, person: person, organization: create(:organization), title: "Volunteer")
      create(:affiliation, person: person, organization: organization, organization_address: create(:address, addressable: organization),
                           title: "Counselor", start_date: 3.years.ago.to_date, end_date: 1.year.ago.to_date)

      expect(person.decorate.work_address_affiliations).to eq([ linked ])
    end
  end

  describe "#unlocked_membership_count" do
    let(:person) { create(:person) }

    before do
      create(:membership, person: person)
      create(:membership, :renewal_off, person: person,
        start_date: Date.current - 3.years, end_date: Date.current - 2.years,
        locked_at: Time.current)
    end

    it "counts only unlocked memberships" do
      expect(person.decorate.unlocked_membership_count).to eq(1)
      expect(person.decorate.multiple_unlocked_memberships?).to be(false)
    end

    it "counts correctly when the association is preloaded" do
      loaded_person = Person.includes(:memberships).find(person.id)

      expect(loaded_person.decorate.unlocked_membership_count).to eq(1)
      expect(loaded_person.decorate.multiple_unlocked_memberships?).to be(false)
    end
  end

  describe ".email_with_type" do
    it "abbreviates a work or personal email and leaves an unknown one bare" do
      expect(described_class.email_with_type("ada@example.com", "work")).to eq("ada@example.com (w)")
      expect(described_class.email_with_type("ada@example.com", "unknown")).to eq("ada@example.com")
    end
  end

  describe "#user_accounts" do
    let(:person) { create(:person) }

    it "lists every login on the person, most recently updated first" do
      older = person.user.tap { |user| user.update_columns(updated_at: 2.days.ago) }
      newer = create(:user, person: person, updated_at: 1.hour.ago)
      create(:user)

      expect(person.decorate.user_accounts).to eq([ newer, older ])
      expect(person.decorate.multiple_user_accounts?).to be(true)
    end

    it "suggests keeping the most recent login that can still sign in" do
      usable = person.user
      create(:user, person: person, confirmed_at: nil, updated_at: 1.minute.from_now)

      expect(person.decorate.suggested_user_account).to eq(usable)
    end

    it "does not flag a person with one login" do
      expect(person.decorate.multiple_user_accounts?).to be(false)
    end
  end

  describe "#news_subscriptions_path" do
    let(:person) { create(:person) }

    it "links to the subscriptions index filtered to this person and the News topic" do
      news = create(:topic_subscription_type, name: "News")

      path = person.decorate.news_subscriptions_path

      expect(path).to include("person_id=#{person.id}")
      expect(path).to include("topic_subscription_type_id=#{news.id}")
    end

    it "still filters by person when no News topic exists" do
      path = person.decorate.news_subscriptions_path

      expect(path).to include("person_id=#{person.id}")
    end
  end

  describe "#page_title_label" do
    let(:view_context) { Draper::ViewContext.current.send(:view_context) }
    let(:person) { create(:person, first_name: "Pat", last_name: "Example", email: "pat@example.org") }

    context "for an admin" do
      before { allow(view_context).to receive(:allowed_to?).with(:full_name?, anything).and_return(true) }

      it "is the full name and email" do
        expect(person.decorate.page_title_label).to eq("Pat Example · pat@example.org")
      end

      it "leaves out a placeholder email" do
        person.update!(email: PlaceholderEmail.first)

        expect(person.decorate.page_title_label).to eq("Pat Example")
      end
    end

    it "is the shown name, without an email, for everyone else" do
      allow(view_context).to receive(:allowed_to?).with(:full_name?, anything).and_return(false)

      expect(person.decorate.page_title_label).to eq(person.name)
    end
  end

  describe "#profile_email" do
    it "shows the person's own email, not the login email" do
      person = create(:person)
      person.update_columns(email: "record@example.com")

      expect(person.decorate.profile_email).to eq("record@example.com")
    end

    it "falls back to the record email" do
      person = create(:person, user: nil, email: "record@example.com", email_2: "secondary@example.com")

      expect(person.decorate.profile_email).to eq("record@example.com")
    end

    it "never returns the admin-only secondary email" do
      person = create(:person, user: nil, email: nil, email_2: "secondary@example.com")

      expect(person.decorate.profile_email).to be_nil
    end

    it "ignores the no-email placeholder" do
      person = create(:person, user: nil, email: PlaceholderEmail.first)

      expect(person.decorate.profile_email).to be_nil
    end
  end

  describe "#profile_email_login?" do
    it "is true when the profile email is the login email" do
      expect(create(:person).decorate.profile_email_login?).to be(true)
    end

    it "is false without a user account" do
      expect(create(:person, user: nil, email: "record@example.com").decorate.profile_email_login?).to be(false)
    end

    it "is false when the profile email isn't the login email" do
      person = create(:person)
      person.update_columns(email: "record@example.com")

      expect(person.decorate.profile_email_login?).to be(false)
    end
  end

  describe "#record_email_differs_from_login?" do
    it "is true when the record email isn't the login email" do
      person = create(:person)
      person.update_columns(email: "stale@example.com")

      expect(person.decorate.record_email_differs_from_login?).to be(true)
    end

    it "ignores letter case" do
      person = create(:person)
      person.update_columns(email: person.user.email.upcase)

      expect(person.decorate.record_email_differs_from_login?).to be(false)
    end

    it "is false without a user account" do
      expect(create(:person, user: nil).decorate.record_email_differs_from_login?).to be(false)
    end
  end

  describe "#profile_email_label" do
    it "marks the login email as the user account" do
      expect(create(:person).decorate.profile_email_label).to eq("primary · user account")
    end

    it "marks a record-only email as primary" do
      person = create(:person, user: nil, email: "record@example.com")

      expect(person.decorate.profile_email_label).to eq("primary")
    end
  end

  describe "#email_2_label" do
    it "adds the email type" do
      expect(build(:person, email_2_type: "personal").decorate.email_2_label).to eq("email2 · personal")
    end

    it "is just email2 without a type" do
      expect(build(:person, email_2_type: nil).decorate.email_2_label).to eq("email2")
    end
  end

  describe "#hidden_profile_pieces" do
    it "is empty when every piece is shared" do
      expect(create(:person, profile_show_email: true).decorate.hidden_profile_pieces).to be_empty
    end

    it "lists hidden pieces that have something to show" do
      person = create(:person, pronouns: "they/them", profile_show_email: true, profile_show_pronouns: false, profile_show_workshops: false)

      expect(person.decorate.hidden_profile_pieces).to eq(%i[profile_show_pronouns profile_show_workshops])
    end

    it "skips hidden pieces with nothing to show" do
      person = create(:person, pronouns: nil, bio: nil, profile_show_email: true, profile_show_pronouns: false, profile_show_bio: false)

      expect(person.decorate.hidden_profile_pieces).to be_empty
    end
  end

  describe "#active_facilitator_organization_names" do
    let(:person) { create(:person) }

    it "returns sorted, unique org names for active facilitator affiliations" do
      beta = create(:organization, name: "Beta Org")
      alpha = create(:organization, name: "Alpha Org")
      create(:affiliation, person: person, organization: beta, type: "facilitator")
      create(:affiliation, person: person, organization: alpha, type: "facilitator")

      expect(person.decorate.active_facilitator_organization_names).to eq([ "Alpha Org", "Beta Org" ])
    end

    it "excludes non-facilitator affiliations" do
      org = create(:organization, name: "Board Org")
      create(:affiliation, person: person, organization: org, title: "Board Member")

      expect(person.decorate.active_facilitator_organization_names).to be_empty
    end

    it "excludes expired facilitator affiliations" do
      org = create(:organization, name: "Past Org")
      create(:affiliation, person: person, organization: org, type: "facilitator", end_date: 1.day.ago)

      expect(person.decorate.active_facilitator_organization_names).to be_empty
    end
  end

  describe "#affiliated_since_date" do
    let(:person) { create(:person) }

    it "returns the earliest affiliation start date" do
      create(:affiliation, person: person, start_date: Date.new(2024, 5, 1))
      create(:affiliation, person: person, start_date: Date.new(2022, 3, 1))
      create(:affiliation, person: person, start_date: Date.new(2023, 8, 1))

      expect(person.decorate.affiliated_since_date).to eq(Date.new(2022, 3, 1))
    end

    it "ignores affiliations without a start date" do
      create(:affiliation, person: person, start_date: nil)
      create(:affiliation, person: person, start_date: Date.new(2021, 1, 1))

      expect(person.decorate.affiliated_since_date).to eq(Date.new(2021, 1, 1))
    end

    it "is nil when there are no affiliations with a start date" do
      create(:affiliation, person: person, start_date: nil)

      expect(person.decorate.affiliated_since_date).to be_nil
    end
  end

  describe "#facilitator_since_year" do
    let(:person) { create(:person) }

    it "returns the earliest facilitator affiliation year, ignoring other roles" do
      create(:affiliation, person: person, title: "Volunteer", start_date: Date.new(2015, 1, 1))
      create(:affiliation, person: person, type: "facilitator", start_date: Date.new(2020, 6, 1))
      expect(person.decorate.facilitator_since_year).to eq(2020)
    end

    it "falls back to member_since for a facilitator affiliation with no start date" do
      person.update!(member_since: Date.new(2018, 3, 1))
      create(:affiliation, person: person, type: "facilitator", start_date: nil)
      expect(person.decorate.facilitator_since_year).to eq(2018)
    end

    it "is nil when the person has never held a facilitator affiliation" do
      person.update!(member_since: Date.new(2018, 3, 1))
      create(:affiliation, person: person, title: "Counselor", start_date: Date.new(2015, 1, 1))
      expect(person.decorate.facilitator_since_year).to be_nil
    end

    it "is nil when the person has no affiliations at all" do
      person.update!(member_since: Date.new(2018, 3, 1))
      expect(person.decorate.facilitator_since_year).to be_nil
    end
  end

  describe "#facilitator_status_label" do
    let(:person) { create(:person) }

    it "is Inactive when the person has never been a facilitator" do
      create(:affiliation, person: person, title: "Volunteer", start_date: 1.year.ago)
      expect(person.decorate.facilitator_status_label).to eq("Inactive")
    end

    it "is Active with a current facilitator affiliation" do
      create(:affiliation, person: person, type: "facilitator", start_date: 1.year.ago, end_date: nil)
      expect(person.decorate.facilitator_status_label).to eq("Active")
    end

    it "is Upcoming when a facilitator affiliation is scheduled but none is active" do
      create(:affiliation, person: person, type: "facilitator", start_date: 1.month.from_now, end_date: nil)
      expect(person.decorate.facilitator_status_label).to eq("Upcoming")
    end

    it "is Inactive when every facilitator term has ended" do
      create(:affiliation, person: person, type: "facilitator", start_date: 3.years.ago, end_date: 1.year.ago)
      expect(person.decorate.facilitator_status_label).to eq("Inactive")
    end
  end

  describe "#latest_membership" do
    it "is the person's newest membership, decorated" do
      person = create(:person)
      create(:membership, :cancelled, person: person, created_at: 2.years.ago)
      newest = create(:membership, person: person)

      expect(person.decorate.latest_membership).to eq(newest)
      expect(person.decorate.latest_membership).to be_decorated
    end

    it "is nil without a membership" do
      expect(create(:person).decorate.latest_membership).to be_nil
    end
  end

  describe "#active_facilitator_affiliations" do
    let(:person) { create(:person) }

    it "lists running facilitator terms, earliest first" do
      later = create(:affiliation, person: person, start_date: 1.year.ago, end_date: nil)
      earlier = create(:affiliation, person: person, start_date: 2.years.ago, end_date: 1.month.from_now)

      expect(person.decorate.active_facilitator_affiliations).to eq([ earlier, later ])
    end

    it "skips upcoming and ended terms and non-facilitator titles" do
      create(:affiliation, person: person, start_date: 1.month.from_now, end_date: nil)
      create(:affiliation, person: person, start_date: 3.years.ago, end_date: 1.year.ago)
      create(:affiliation, person: person, title: "Board member", start_date: 1.year.ago)

      expect(person.decorate.active_facilitator_affiliations).to be_empty
    end
  end

  describe "#recent_facilitator_training_registrations" do
    let(:person) { create(:person) }

    it "returns their latest facilitator trainings, newest first, ignoring other events" do
      old_training = create(:event, facilitator_training: true, start_date: 3.years.ago, end_date: 3.years.ago + 1.day)
      recent_training = create(:event, facilitator_training: true, start_date: 1.month.ago, end_date: 1.month.ago + 1.day)
      other_event = create(:event, facilitator_training: false, start_date: 1.week.ago, end_date: 1.week.ago + 1.day)
      old_registration = create(:event_registration, registrant: person, event: old_training, status: "attended")
      recent_registration = create(:event_registration, registrant: person, event: recent_training, status: "no_show")
      create(:event_registration, registrant: person, event: other_event)

      expect(person.decorate.recent_facilitator_training_registrations).to eq([ recent_registration, old_registration ])
    end

    it "caps the list" do
      4.times do |i|
        event = create(:event, facilitator_training: true, start_date: (i + 1).months.ago, end_date: (i + 1).months.ago + 1.day)
        create(:event_registration, registrant: person, event: event)
      end

      expect(person.decorate.recent_facilitator_training_registrations.size).to eq(3)
    end
  end

  describe "#affiliated_since_note" do
    let(:person) { create(:person) }

    it "surfaces the affiliation start when it differs from the facilitator start" do
      create(:affiliation, person: person, title: "Board Member", start_date: Date.new(2015, 3, 1))
      create(:affiliation, person: person, type: "facilitator", start_date: Date.new(2018, 8, 1))

      expect(person.decorate.affiliated_since_note).to eq("Affiliated since Mar 2015")
    end

    it "is nil when the affiliation and facilitator starts share a month and year" do
      create(:affiliation, person: person, type: "facilitator", start_date: Date.new(2018, 8, 1))

      expect(person.decorate.affiliated_since_note).to be_nil
    end

    it "is nil when there is no affiliation start date" do
      create(:affiliation, person: person, start_date: nil)

      expect(person.decorate.affiliated_since_note).to be_nil
    end
  end

  describe "#full_name_with_display_name" do
    it "shows just the full name when that is how the person is displayed" do
      person = build(:person, first_name: "Mariana", last_name: "Lopez", display_name_preference: "full_name")

      expect(person.decorate.full_name_with_display_name).to eq("Mariana Lopez")
    end

    it "adds the display name in parens when it differs" do
      person = build(:person, first_name: "Mariana", last_name: "Lopez",
                              display_name_preference: "first_name_last_initial")

      expect(person.decorate.full_name_with_display_name).to eq("Mariana Lopez (Mariana L.)")
    end
  end

  describe "staff card details" do
    let(:person) { create(:person, profile_show_member_since: true) }

    it "reads organization, facilitator-since, and experience from affiliations" do
      org = create(:organization, name: "Harbor House")
      create(:affiliation, :facilitator, person: person, organization: org, start_date: Date.new(Date.current.year - 4, 1, 1))

      decorated = person.reload.decorate
      expect(decorated.staff_card_organization).to eq(org)
      expect(decorated.staff_card_facilitator_since.year).to eq(Date.current.year - 4)
      expect(decorated.staff_card_experience).to eq([ :seasoned_facilitator, "Seasoned facilitator" ])
    end

    it "hides facilitator-since and experience when the profile hides member since" do
      person.update!(profile_show_member_since: false)
      create(:affiliation, :facilitator, person: person, start_date: 12.years.ago.to_date)

      decorated = person.reload.decorate
      expect(decorated.staff_card_facilitator_since).to be_nil
      expect(decorated.staff_card_experience).to be_nil
    end

    it "returns no sectors or age groups when the profile hides them" do
      person.update!(profile_show_sectors: false, profile_show_age_ranges: false)

      decorated = person.decorate
      expect(decorated.staff_card_sector_items).to eq([])
      expect(decorated.staff_card_primary_age_groups).to eq([])
      expect(decorated.staff_card_additional_age_groups).to eq([])
    end
  end

  describe "author badges" do
    let(:author) { create(:person) }
    let(:labels) { ->(person) { person.reload.decorate.badges.map { |badge| badge[:label] } } }

    it "credits the person named as author, even without a login" do
      create(:story, author: author)
      create(:workshop, author: author)
      create(:workshop_variation, author: author)

      expect(labels.call(author)).to include("Story Author", "Workshop Author", "Workshop Variation Author")
    end

    it "credits a story's co-author" do
      create(:story, author: create(:person), co_author: author)

      expect(labels.call(author)).to include("Story Author")
    end

    it "credits community news and resource authors" do
      create(:community_news, author: author)
      create(:resource, author: author)
      create(:video_recording, author: author)

      expect(labels.call(author)).to include("Community News Author", "Resource Author", "Video Author")
    end

    it "credits idea authors, including a story idea's co-author" do
      create(:story_idea, author: author)
      create(:workshop_idea, author: author)
      create(:workshop_variation_idea, author: author)
      co_author = create(:person)
      create(:story_idea, author: create(:person), co_author: co_author)

      expect(labels.call(author)).to include("Story Idea Author", "Workshop Idea Author", "Workshop Variation Idea Author")
      expect(labels.call(co_author)).to include("Story Idea Author")
    end

    it "doesn't credit the account that only entered the records" do
      entered_by = create(:user, person: create(:person))
      create(:story, author: author, created_by: entered_by)
      create(:workshop, author: author, created_by: entered_by)
      create(:workshop_variation, author: author, created_by: entered_by)
      create(:community_news, author: author, created_by: entered_by)
      create(:resource, author: author, created_by: entered_by)
      create(:video_recording, author: author, created_by: entered_by)
      create(:story_idea, author: author, created_by: entered_by)
      create(:workshop_idea, author: author, created_by: entered_by)
      create(:workshop_variation_idea, author: author, created_by: entered_by)

      expect(labels.call(entered_by.person)).not_to include("Story Author", "Workshop Author", "Workshop Variation Author",
                                                            "Community News Author", "Resource Author", "Video Author", "Story Idea Author",
                                                            "Workshop Idea Author", "Workshop Variation Idea Author")
    end
  end
end
