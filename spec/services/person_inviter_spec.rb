require "rails_helper"

RSpec.describe PersonInviter do
  # Referenced up front so lazily creating the admin doesn't skew User.count
  # assertions inside the expectation blocks below.
  let!(:sender) { create(:user, :admin) }

  describe ".call" do
    it "creates a portal account for a person who has none and sends the invite" do
      person = create(:person, user: nil, email: "newbie@example.com")

      result = nil
      expect {
        result = described_class.call(person: person, sender: sender)
      }.to change { person.reload.user }.from(nil)
        .and have_enqueued_mail(PasswordlessMailer, :sign_in)

      expect(result.invited).to be(true)
      user = person.reload.user
      expect(user.email).to eq("newbie@example.com")
      expect(user.has_role?(:basic)).to be(true)
      expect(user.passwordless_tokens.available.count).to eq(1)
    end

    it "invites an existing unconfirmed user without creating a second account" do
      person = create(:person, user: create(:user, :unconfirmed, :no_basic, email: "pending@example.com"))

      expect {
        result = described_class.call(person: person, sender: sender)
        expect(result.invited).to be(true)
      }.to have_enqueued_mail(PasswordlessMailer, :sign_in)
        .and change(User, :count).by(0)
    end

    it "forwards the bulk flag" do
      user = create(:user, :unconfirmed, :no_basic, email: "pending@example.com")
      person = create(:person, user: user)

      expect(AccountInviter).to receive(:call).with(user, sender: sender, bulk: true)

      described_class.call(person: person, sender: sender, bulk: true)
    end

    it "skips a person who already has portal access" do
      person = create(:person)
      AccountRoles.grant!(person.user, :basic)

      expect {
        result = described_class.call(person: person, sender: sender)
        expect(result.invited).to be(false)
        expect(result.reason).to eq(:already_invited)
      }.not_to have_enqueued_mail(PasswordlessMailer, :sign_in)
    end

    it "invites a confirmed person who does not have access yet" do
      person = create(:person, :without_access) # factory associates a confirmed user

      expect {
        result = described_class.call(person: person, sender: sender)
        expect(result.invited).to be(true)
      }.to have_enqueued_mail(PasswordlessMailer, :sign_in)
    end

    it "invites a super user who has not been granted basic access" do
      person = create(:person, :without_access)
      person.user.update!(super_user: true)

      expect {
        result = described_class.call(person: person, sender: sender)
        expect(result.invited).to be(true)
      }.to have_enqueued_mail(PasswordlessMailer, :sign_in)

      expect(person.user.reload.has_role?(:basic)).to be(true)
    end

    it "skips a person with no email address" do
      person = create(:person, user: nil, email: nil, email_2: nil)

      expect {
        result = described_class.call(person: person, sender: sender)
        expect(result.invited).to be(false)
        expect(result.reason).to eq(:no_email)
      }.not_to change(User, :count)
      expect(ActionMailer::Base.deliveries).to be_empty
    end

    it "skips a person whose only address is the no-email placeholder" do
      person = create(:person, user: nil, email: PlaceholderEmail.first, email_2: nil)

      expect {
        result = described_class.call(person: person, sender: sender)
        expect(result.invited).to be(false)
        expect(result.reason).to eq(:no_email)
      }.not_to change(User, :count)
      expect(ActionMailer::Base.deliveries).to be_empty
    end
  end
end
