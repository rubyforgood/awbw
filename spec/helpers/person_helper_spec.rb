require "rails_helper"

RSpec.describe PersonHelper, type: :helper do
  describe "#person_email_account_conflict" do
    it "returns the other person's user when the email is already on another account" do
      person = create(:person, :without_user, email: "shared@example.com")
      other_person = create(:person, :without_user)
      other_user = create(:user, email: "shared@example.com", person: other_person)

      expect(helper.person_email_account_conflict(person)).to eq(other_user)
    end

    it "returns nil when the person already has a user" do
      person = create(:person, email: "own@example.com")

      expect(helper.person_email_account_conflict(person)).to be_nil
    end

    it "returns nil when the person has no email" do
      person = create(:person, :without_user, email: nil)

      expect(helper.person_email_account_conflict(person)).to be_nil
    end
  end

  describe "#person_name" do
    let(:person) { build(:person, first_name: "Jane", last_name: "Doe", display_name_preference: "first_name_last_initial") }

    it "shows the full name to a viewer allowed to see it" do
      allow(helper).to receive(:allowed_to?).with(:full_name?, person).and_return(true)

      expect(helper.person_name(person)).to eq("Jane Doe")
    end

    it "notes a death to a viewer allowed to see the full name" do
      person.deceased = true
      allow(helper).to receive(:allowed_to?).with(:full_name?, person).and_return(true)

      expect(helper.person_name(person)).to eq("Jane Doe (deceased)")
    end

    it "shows the preferred name to anyone else" do
      allow(helper).to receive(:allowed_to?).with(:full_name?, person).and_return(false)

      expect(helper.person_name(person)).to eq("Jane D.")
    end

    it "resolves a user to their person" do
      user = build(:user, person:)
      allow(helper).to receive(:allowed_to?).with(:full_name?, person).and_return(true)

      expect(helper.person_name(user)).to eq("Jane Doe")
    end

    it "falls back to the name of a user without a person" do
      user = build(:user, person: nil, email: "nobody@example.com")

      expect(helper.person_name(user)).to eq("nobody@example.com")
    end

    it "is nil without a record" do
      expect(helper.person_name(nil)).to be_nil
    end
  end

  describe "#person_profile_button" do
    let(:person) { create(:person, user: create(:user, unconfirmed_email: unconfirmed)) }

    before do
      allow(helper).to receive(:allowed_to?).with(:full_name?, person).and_return(false)
      allow(helper).to receive(:allowed_to?).with(:show_email_change?, person).and_return(authorized)
      allow(helper).to receive(:allowed_to?).with(:snapshot?, person).and_return(false)
    end

    context "when an email change is pending and the viewer may see it" do
      let(:unconfirmed) { "new@example.com" }
      let(:authorized) { true }

      it "renders the pending email-change warning with the new address" do
        html = helper.person_profile_button(person)

        expect(html).to include("fa-triangle-exclamation")
        expect(html).to include("new@example.com")
      end
    end

    context "when the viewer may not see the change" do
      let(:unconfirmed) { "new@example.com" }
      let(:authorized) { false }

      it "omits the warning" do
        expect(helper.person_profile_button(person)).not_to include("fa-triangle-exclamation")
      end
    end

    context "when no email change is pending" do
      let(:unconfirmed) { nil }
      let(:authorized) { true }

      it "omits the warning" do
        expect(helper.person_profile_button(person)).not_to include("fa-triangle-exclamation")
      end
    end

    context "when an admin sees a deceased person" do
      let(:unconfirmed) { nil }
      let(:authorized) { true }

      it "wraps the name so (deceased) stays visible" do
        person.update!(deceased: true)
        allow(helper).to receive(:allowed_to?).with(:full_name?, person).and_return(true)

        html = helper.person_profile_button(person)

        expect(html).to include("#{person.full_name} (deceased)")
        expect(html).to include("break-words")
      end
    end

    context "frame breakout" do
      let(:unconfirmed) { nil }
      let(:authorized) { true }

      it "forwards a caller's data-turbo-frame onto the link so call sites can break out of a frame" do
        link = Nokogiri::HTML(
          helper.person_profile_button(person, data: { turbo_frame: "_top" })
        ).at_css("a")
        expect(link["data-turbo-frame"]).to eq("_top")
      end
    end
    context "when the viewer may open a snapshot" do
      let(:unconfirmed) { nil }
      let(:authorized) { true }

      before do
        allow(helper).to receive(:allowed_to?).with(:snapshot?, person).and_return(true)
      end

      it "renders the snapshot trigger as a sibling of the profile link" do
        html = Nokogiri::HTML(helper.person_profile_button(person))
        profile_link = html.at_css("a[href='#{person_path(person)}']")
        snapshot_link = html.at_css("a[href='#{person_snapshot_path(person)}']")

        expect(snapshot_link).to be_present
        expect(profile_link.at_css("a")).to be_nil
      end

      context "when an email change is pending" do
        let(:unconfirmed) { "new@example.com" }

        it "places the warning below the snapshot trigger" do
          html = Nokogiri::HTML(helper.person_profile_button(person))

          expect(html.at_css("[data-testid='pending-email-warning']")[:class].split).to include("absolute", "bottom-1")
        end

        it "keeps the warning inline on a compact card" do
          html = Nokogiri::HTML(helper.person_profile_button(person, compact: true))

          expect(html.at_css("[data-testid='pending-email-warning']")[:class].split).to include("ml-auto")
        end
      end
    end
  end

  describe "#person_edit_button" do
    let(:person) { create(:person, first_name: "Aisha", last_name: "Sharma") }

    before do
      allow(helper).to receive(:allowed_to?).with(:snapshot?, person).and_return(false)
    end

    it "links to the person's edit page, not the profile" do
      html = helper.person_edit_button(person)

      expect(html).to include(%(href="#{edit_person_path(person)}"))
      expect(html).not_to include(%(href="#{person_path(person)}"))
    end

    it "reads 'Edit' before the person's name and shows no avatar" do
      html = helper.person_edit_button(person)

      expect(html).to include("Edit")
      expect(html).to include("Aisha Sharma")
      expect(html).not_to include("rounded-full")
    end

    it "shows the full name even when the person's display preference is abbreviated" do
      person.update!(display_name_preference: "first_name_only")

      expect(helper.person_edit_button(person)).to include("Aisha Sharma")
    end

    it "renders the email subtitle when given" do
      expect(helper.person_edit_button(person, subtitle: "aisha@example.com")).to include("aisha@example.com")
    end

    it "reads inline in :prefix layout and stacks in :eyebrow layout" do
      expect(helper.person_edit_button(person, layout: :prefix)).to include("items-baseline gap-1.5")
      expect(helper.person_edit_button(person, layout: :eyebrow)).not_to include("items-baseline gap-1.5")
    end

    it "forwards a caller's data-turbo-frame onto the link so call sites can break out of a frame" do
      link = Nokogiri::HTML(helper.person_edit_button(person, data: { turbo_frame: "_top" })).at_css("a")
      expect(link["data-turbo-frame"]).to eq("_top")
    end

    context "when the viewer may open a snapshot" do
      before do
        allow(helper).to receive(:allowed_to?).with(:snapshot?, person).and_return(true)
        allow(helper).to receive(:allowed_to?).with(:full_name?, person).and_return(true)
      end

      it "renders the snapshot trigger as a sibling of the edit link" do
        html = Nokogiri::HTML(helper.person_edit_button(person))

        edit_link = html.at_css("a[href='#{edit_person_path(person)}']")
        expect(edit_link).to be_present
        expect(edit_link.at_css("a")).to be_nil

        snapshot_link = html.at_css("a[href='#{person_snapshot_path(person)}']")
        expect(snapshot_link).to be_present
        expect(snapshot_link["data-turbo-stream"]).to eq("true")
      end

      it "keeps the name clear of the snapshot trigger" do
        html = Nokogiri::HTML(helper.person_edit_button(person))

        expect(html.at_css("a[href='#{edit_person_path(person)}']")[:class].split).to include("pr-8")
      end

      it "shrinks the trigger to fit a compact card" do
        html = Nokogiri::HTML(helper.person_edit_button(person, compact: true))

        snapshot_link = html.at_css("a[href='#{person_snapshot_path(person)}']")
        expect(snapshot_link[:class].split).to include("h-5", "w-5")
        expect(html.at_css("a[href='#{edit_person_path(person)}']")[:class].split).to include("pr-7")
      end
    end

    context "when the viewer may not open a snapshot" do
      it "renders no snapshot trigger" do
        expect(helper.person_edit_button(person)).not_to include(person_snapshot_path(person))
      end
    end
  end

  describe "#user_button" do
    let(:user) { create(:user, person: create(:person, first_name: "Cara", last_name: "Lang")) }

    it "links to the user's show page for a viewer who may see it" do
      allow(helper).to receive(:allowed_to?).with(:show?, user).and_return(true)
      html = helper.user_button(user)

      expect(html).to include(%(href="#{user_path(user)}"))
      expect(html).to include("Cara Lang")
    end

    it "renders a plain name, not a link, when the viewer may not see the user" do
      allow(helper).to receive(:allowed_to?).with(:show?, user).and_return(false)
      html = helper.user_button(user)

      expect(html).not_to include("href=")
      expect(html).to include("Cara Lang")
    end

    it "forwards a caller's data-turbo-frame onto the link so call sites can break out of a frame" do
      allow(helper).to receive(:allowed_to?).with(:show?, user).and_return(true)
      link = Nokogiri::HTML(helper.user_button(user, data: { turbo_frame: "_top" })).at_css("a")
      expect(link["data-turbo-frame"]).to eq("_top")
    end
  end

  describe "#person_activity_path" do
    it "opens the person's all-time activity with account and interaction noise hidden" do
      person = create(:person)
      uri = URI.parse(helper.person_activity_path(person))
      query = Rack::Utils.parse_nested_query(uri.query)

      expect(uri.path).to eq(admin_activities_events_path)
      expect(query).to include("person_id" => person.id.to_s, "time_period" => "all_time",
                               "audience" => %w[visitors users staff], "hide_account" => "1", "hide_interactions" => "1")
    end
  end

  describe "#person_snapshot_link" do
    let(:person) { build_stubbed(:person, first_name: "Jane", last_name: "Doe") }

    before do
      allow(helper).to receive(:allowed_to?).with(:full_name?, person).and_return(true)
    end

    it "renders a turbo-stream trigger when the viewer may open a snapshot" do
      allow(helper).to receive(:allowed_to?).with(:snapshot?, person).and_return(true)
      link = Nokogiri::HTML(helper.person_snapshot_link(person)).at_css("a")

      expect(link["href"]).to eq(person_snapshot_path(person))
      expect(link["data-turbo-stream"]).to eq("true")
      expect(link["data-turbo"]).to eq("true")
      expect(link["aria-label"]).to eq("Snapshot for Jane Doe")
      expect(link.at_css("i")["class"]).to include("fa-window-restore")
    end

    it "renders nothing when the viewer may not open a snapshot" do
      allow(helper).to receive(:allowed_to?).with(:snapshot?, person).and_return(false)

      expect(helper.person_snapshot_link(person)).to be_nil
    end

    it "shrinks to fit a single-line card when compact" do
      allow(helper).to receive(:allowed_to?).with(:snapshot?, person).and_return(true)
      link = Nokogiri::HTML(helper.person_snapshot_link(person, compact: true)).at_css("a")

      expect(link[:class].split).to include("h-5", "w-5")
      expect(link.at_css("i")["class"]).to include("text-2xs")
    end
  end

  describe "#user_link" do
    let(:user) { create(:user, person: create(:person, first_name: "Cara", last_name: "Lang")) }

    it "renders a plain text link to the user's show page for a viewer who may see it" do
      allow(helper).to receive(:allowed_to?).with(:show?, user).and_return(true)
      link = Nokogiri::HTML(helper.user_link(user)).at_css("a")

      expect(link["href"]).to eq(user_path(user))
      expect(link.text).to eq("Cara Lang")
      expect(link["class"]).to include("hover:underline")
    end

    it "renders a plain name, not a link, when the viewer may not see the user" do
      allow(helper).to receive(:allowed_to?).with(:show?, user).and_return(false)
      html = helper.user_link(user)

      expect(html).not_to include("href=")
      expect(html).to include("Cara Lang")
    end
  end
end
