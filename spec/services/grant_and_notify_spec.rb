require "rails_helper"

RSpec.describe GrantAndNotify do
  it "grants basic, issues a code, and queues the sign-in email" do
    user = create(:user, :no_basic)
    sender = create(:user, :admin)

    expect {
      described_class.call(user: user, sender: sender)
    }.to change { user.has_role?(:basic) }.from(false).to(true)
      .and change { user.passwordless_tokens.count }.by(1)
      .and have_enqueued_mail(PasswordlessMailer, :sign_in)

    expect(user.passwordless_tokens.available.count).to eq(1)
  end

  it "records the sign-in instructions on the user's communication history" do
    user = create(:user, :no_basic)

    expect {
      described_class.call(user: user)
    }.to change {
      Notification.where(noticeable: user, kind: "sign_in_instructions").count
    }.by(1)
  end

  it "sends to an existing account without changing access" do
    user = create(:user)

    result = described_class.call(user: user)

    expect(result.status).to eq(:sent)
    expect(result).to be_sent
  end

  it "sends to a person who already has a login" do
    person = create(:person)

    result = described_class.call(person: person)

    expect(result.status).to eq(:sent)
    expect(result.user).to eq(person.user)
  end

  it "targets a pending email change" do
    user = create(:user)
    user.update_columns(unconfirmed_email: "new@example.com")

    expect {
      described_class.call(user: user)
    }.to have_enqueued_mail(PasswordlessMailer, :sign_in)

    expect(Notification.where(noticeable: user, kind: "sign_in_instructions").last.recipient_email)
      .to eq("new@example.com")
  end

  it "refuses a pending email already used by another account" do
    user = create(:user)
    user.update_columns(unconfirmed_email: "taken@example.com")
    create(:user, email: "taken@example.com")

    expect(described_class.call(user: user).status).to eq(:email_taken)
  end

  it "creates an account for a person and sends the link" do
    person = create(:person_without_user, email: "new-person@example.com")

    expect {
      @result = described_class.call(person: person)
    }.to change(User, :count).by(1)
      .and have_enqueued_mail(PasswordlessMailer, :sign_in)

    expect(@result.status).to eq(:created)
    expect(@result.user).to eq(person.reload.user)
    expect(person.user).to be_basic_access
  end

  it "restores revoked basic access" do
    user = create(:user)
    AccountRoles.end!(user, :basic, reason: "revoked")

    result = described_class.call(user: user.reload)

    expect(result.status).to eq(:restored)
    expect(user.reload).to be_basic_access
  end

  it "refuses a locked account" do
    user = create(:user, :locked)

    expect(described_class.call(user: user).status).to eq(:locked)
  end

  it "refuses an inactive account" do
    user = create(:user, inactive: true)

    expect(described_class.call(user: user).status).to eq(:inactive)
  end

  it "reports a person without an email" do
    person = create(:person_without_user, email: nil, email_2: nil)

    expect(described_class.call(person: person).status).to eq(:no_email)
  end

  it "reports a placeholder email as missing" do
    person = create(:person_without_user, email: PlaceholderEmail.first)

    expect(described_class.call(person: person).status).to eq(:no_email)
  end
end
