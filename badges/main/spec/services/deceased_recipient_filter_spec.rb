require "rails_helper"

RSpec.describe DeceasedRecipientFilter do
  let(:deceased) { create(:person, email: "gone@example.com", email_2: "gone2@example.com", deceased: true) }
  let(:living) { create(:person, email: "here@example.com") }

  def deliver(**headers)
    ActionMailer::Base.mail(from: "programs@example.com", subject: "Hi", body: "Hi", **headers).deliver_now
  end

  describe "as a mail interceptor" do
    before { deceased && living }

    it "cancels a send to only a deceased person" do
      expect { deliver(to: "Gone@Example.com") }.not_to change { ActionMailer::Base.deliveries.count }
    end

    it "blocks their secondary email and login email" do
      deceased.user.update_columns(email: "login@example.com")

      expect { deliver(to: [ "gone2@example.com", "login@example.com" ]) }.not_to change { ActionMailer::Base.deliveries.count }
    end

    it "drops the deceased address and still sends to the living" do
      deliver(to: "here@example.com", cc: "gone@example.com", bcc: "gone2@example.com")

      sent = ActionMailer::Base.deliveries.last
      expect(sent.to).to eq [ "here@example.com" ]
      expect(sent.cc).to be_blank
      expect(sent.bcc).to be_blank
    end

    it "still sends to an address a living person shares" do
      create(:person, email: "gone@example.com", first_name: "Shared", user: nil)

      expect { deliver(to: "gone@example.com") }.to change { ActionMailer::Base.deliveries.count }.by(1)
    end
  end

  describe ".blocked?" do
    before { deceased }

    it { expect(described_class.blocked?("gone@example.com")).to be true }
    it { expect(described_class.blocked?("someone@example.com")).to be false }
    it { expect(described_class.blocked?(nil)).to be false }
  end
end
