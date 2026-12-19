require "rails_helper"

RSpec.describe PasswordlessMailer do
  let(:user) { create(:user) }
  let(:passwordless_token) { PasswordlessToken.issue!(user: user) }

  it "emails the sign-in link and code" do
    mail = described_class.sign_in(passwordless_token)

    expect(mail.to).to eq([ user.email ])
    expect(mail.subject).to include("sign-in code")
    expect(mail.body.encoded).to include(passwordless_token.token)
    expect(mail.body.encoded).to include(
      confirm_passwordless_token_url(identifier: passwordless_token.identifier, token: passwordless_token.token)
    )
  end

  it "renders the code when the record is reloaded and the token is passed in" do
    raw = passwordless_token.token
    reloaded = PasswordlessToken.find(passwordless_token.id)

    mail = described_class.sign_in(reloaded, token: raw)

    expect(mail.body.encoded).to include(raw)
    expect(mail.body.encoded).to include(
      confirm_passwordless_token_url(identifier: reloaded.identifier, token: raw)
    )
  end

  it "uses the invite copy for an invitation" do
    mail = described_class.sign_in(passwordless_token, invite: true)

    expect(mail.subject).to include("invited")
    expect(mail.body.encoded).to include("An account has been created for you")
  end
end
