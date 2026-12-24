require "rails_helper"

RSpec.describe WelcomeMailer do
  let(:user) { create(:user, :with_person) }

  it "sends the generic welcome pointing at the portal" do
    mail = described_class.training(user)

    expect(mail.to).to eq([ user.email ])
    expect(mail.subject).to eq("Welcome to the AWBW Portal")
    expect(mail.body.encoded).to include("Your account is ready")
    expect(mail.body.encoded).to include(root_url)
  end

  it "carries no sign-in code" do
    mail = described_class.training(user)

    expect(mail.body.encoded).not_to include("sign-in code")
    expect(mail.body.encoded).not_to include("Enter this code")
  end
end
