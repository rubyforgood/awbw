require "rails_helper"

RSpec.describe PasswordlessTokenPurgeJob do
  it "deletes tokens older than the retention window" do
    old_token = PasswordlessToken.issue!(user: create(:user))
    old_token.update_columns(created_at: (PasswordlessToken::RETENTION + 1.day).ago)
    recent_token = PasswordlessToken.issue!(user: create(:user))

    described_class.perform_now

    expect(PasswordlessToken.exists?(old_token.id)).to be(false)
    expect(PasswordlessToken.exists?(recent_token.id)).to be(true)
  end
end
