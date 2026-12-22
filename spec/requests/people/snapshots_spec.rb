require "rails_helper"

RSpec.describe "Person snapshots", type: :request do
  let(:person) do
    create(:person, first_name: "Jordan", last_name: "Sample", email: "jordan.sample@example.com").tap do |record|
      create(:affiliation, person: record, organization: create(:organization, name: "Harbor House"),
             type: "facilitator", start_date: 1.year.ago, inactive: false)
    end
  end

  context "as an admin" do
    before { sign_in create(:user, :admin) }

    it "renders the snapshot sections" do
      event = create(:event, title: "Facilitator Training", facilitator_training: true,
                     start_date: Date.new(2025, 6, 4), end_date: Date.new(2025, 6, 6))
      registration = create(:event_registration, registrant: person, event: event, status: "attended")
      registration.organizations << create(:organization, name: "Lakeside Center")
      membership = create(:membership, person: person, start_date: Date.current,
                           end_date: Date.current + 1.year)

      get person_snapshot_path(person)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Jordan Sample")
      expect(response.body).to include("Harbor House")
      expect(response.body).to include("Facilitator Training")
      expect(response.body).to include(membership.decorate.period_label)
      expect(response.body).to include(">Affiliated since #{1.year.ago.strftime("%b %Y")}</h2>")
      expect(response.body).not_to include(">Affiliations</h2>")
      expect(response.body).to include(">Facilitator trainings</h2>")
      expect(response.body).to match(/\d{4} · Lakeside Center</)
      expect(response.body).to include(">Membership</h2>")
    end

    it "badges a partial attendance" do
      event = create(:event, facilitator_training: true)
      create(:event_registration, registrant: person, event:, status: "incomplete_attendance")

      get person_snapshot_path(person)

      expect(response.body).to include("<span>Partial</span>")
    end

    it "shows the user account state badge, admin chip and pending email change as one link" do
      person.user.update_columns(super_user: true, locked_at: Time.zone.local(2026, 11, 12, 12),
                                 failed_attempts: Devise.maximum_attempts, unconfirmed_email: "new.address@example.com")

      get person_snapshot_path(person)

      expect(response.body).to include("User account")
      expect(response.body).to include("fa-user-shield", "Date not recorded")
      expect(response.body).to include("fa-lock")
      expect(response.body).to include("#{Devise.maximum_attempts} failed logins · Nov 12, 2026")
      expect(response.body).not_to include("Current login")
      expect(response.body).to include("Email change pending: new.address@example.com")
      expect(response.body.scan('title="Open user account"').size).to eq(1)
      expect(response.body).to include(user_path(person.user))
    end

    it "shows when the person record was last updated and created" do
      person.update_columns(created_at: Time.zone.local(2024, 3, 5, 9), updated_at: Time.zone.local(2026, 11, 2, 14))

      get person_snapshot_path(person)

      expect(response.body).to include("Updated Nov 2, 2026", "Created Mar 5, 2024")
    end

    it "shows a locked, never-invited account as two rows" do
      person.user.update_columns(locked_at: Time.current, confirmed_at: nil, welcome_instructions_sent_at: nil)

      get person_snapshot_path(person)

      expect(response.body).to include(">Locked</span>", ">Not invited</span>")
    end

    it "says when the person has no user account" do
      person.user.destroy!

      get person_snapshot_path(person)

      expect(response.body).to include("No account")
      expect(response.body).to include("Can't log in until an account is created")
    end

    it "shows the account that owns the person's email when none is linked to them" do
      account = create(:user, email: "unlinked.login@example.com")
      unlinked = create(:person, :without_user, email: "unlinked.login@example.com")

      get person_snapshot_path(unlinked)

      expect(response.body).to include('title="Open user account"', user_path(account))
      expect(response.body).to include("Not linked to this person")
      expect(response.body).not_to include("No account")
    end

    it "shows only the no-account row when there is nothing else to snapshot" do
      empty_person = create(:person, :without_user, first_name: "Empty", last_name: "Snapshot")

      get person_snapshot_path(empty_person)

      expect(response.body).to include("No account")
      expect(response.body).not_to include(">Affiliations</h2>")
      expect(response.body).not_to include(">Facilitator trainings</h2>")
      expect(response.body).not_to include(">Membership</h2>")
    end

    it "shows the affiliated since heading when every affiliation has ended" do
      former = create(:person, :without_user)
      create(:affiliation, person: former, organization: create(:organization),
             start_date: Date.new(2020, 3, 1), end_date: Date.new(2021, 1, 1))

      get person_snapshot_path(former)

      expect(response.body).to include(">Affiliated since Mar 2020</h2>")
    end

    it "leaves the status pill blank for a JA-only org" do
      staffer = create(:person, :without_user)
      create(:affiliation, person: staffer, organization: create(:organization, name: "Riverbend Shelter"),
             title: "Program Director", start_date: 1.year.ago, inactive: false)

      get person_snapshot_path(staffer)

      expect(response.body).to include("Riverbend Shelter", "Program Director")
      expect(response.body).not_to include("fa-circle-check")
    end

    it "answers a turbo stream request by filling the snapshot mount with the dialog" do
      get person_snapshot_path(person), headers: { "Accept" => "text/vnd.turbo-stream.html" }

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("text/vnd.turbo-stream.html")
      expect(response.body).to include('<turbo-stream action="update" target="modal_mount">')
      expect(response.body).to include("<dialog")
      expect(response.body).to include("Jordan Sample")
      expect(response.body).to include(edit_person_path(person))
      expect(response.body).to include(comments_and_communications_path(person_id: person.id))
    end

    it "renders the snapshot trigger beside the person card on the people index" do
      person
      get people_path, headers: { "Turbo-Frame" => "people_results" }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(person_snapshot_path(person))
      expect(response.body).to include("Snapshot for Jordan Sample")
    end
  end

  context "as a non-admin" do
    before { sign_in create(:user, :with_person) }

    it "redirects away instead of rendering the snapshot" do
      get person_snapshot_path(person)

      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to include("not authorized")
    end
  end
end
