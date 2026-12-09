require "rails_helper"

RSpec.describe "Registrants account column", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:event) { create(:event, facilitator_training: true) }
  let!(:registration) { create(:event_registration, event: event, registrant: person) }

  before { sign_in admin }

  def account_cell
    Nokogiri::HTML(response.body).at_css("td[data-column-toggle-col='confirmed']")
  end

  context "when the registrant has no account" do
    let(:person) { create(:person, :without_user, email: "new@example.com") }

    it "offers to create the user and give basic" do
      get registrants_event_path(event)

      expect(account_cell.text).to include("Create user")
    end
  end

  context "when the account is revoked" do
    let(:person) do
      create(:person, :without_access, email: "revoked@example.com").tap do |record|
        AccountRoles.grant!(record.user, :basic)
        AccountRoles.end!(record.user, :basic, reason: "revoked")
      end
    end

    it "shows the revocation and offers a regrant" do
      get registrants_event_path(event)

      expect(account_cell.text).to include("Revoked")
      expect(account_cell.text).to include("Regrant basic")
    end
  end

  context "when the registrant has basic but has not been welcomed" do
    let(:person) { create(:person, email: "basic@example.com") }

    it "offers to send the welcome" do
      get registrants_event_path(event)

      expect(account_cell.text).to include("Send welcome")
    end
  end

  context "when the registrant was welcomed and has a membership" do
    let(:person) { create(:person, email: "welcomed@example.com") }

    it "shows the full-access check and what it means" do
      create(:notification, noticeable: registration, kind: "welcome_instructions",
             notification_type: 1, recipient_role: :person,
             recipient_email: person.preferred_email)
      create(:membership, person: person, start_date: Date.current,
             end_date: Membership::INVOICE_PERIOD.from_now.to_date - 1.day)

      get registrants_event_path(event)

      title = account_cell.at_css("a[title]")["title"]
      expect(title).to include("welcome sent")
      expect(title).to include("membership started")
    end
  end

  context "for a regular event" do
    let(:event) { create(:event) }
    let(:person) { create(:person) }

    it "shows the access check without a welcome step" do
      get registrants_event_path(event)

      expect(account_cell.text.strip).to be_blank
      expect(account_cell.at_css("a[title]")["title"]).to eq("Portal access")
    end
  end
end
