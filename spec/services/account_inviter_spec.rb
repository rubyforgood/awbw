require "rails_helper"

RSpec.describe AccountInviter do
  it "grants basic, issues a code, and queues the invite email" do
    user = create(:user, :no_basic)
    sender = create(:user, :admin)

    expect {
      described_class.call(user, sender: sender)
    }.to change { user.has_role?(:basic) }.from(false).to(true)
      .and change { user.passwordless_tokens.count }.by(1)
      .and have_enqueued_mail(PasswordlessMailer, :sign_in)

    expect(user.passwordless_tokens.available.count).to eq(1)
  end
end
