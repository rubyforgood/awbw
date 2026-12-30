class AccountInviter
  def self.call(user, sender: nil, bulk: false)
    new(user, sender: sender, bulk: bulk).call
  end

  def initialize(user, sender: nil, bulk: false)
    @user = user
    @sender = sender
    @bulk = bulk
  end

  def call
    AccountRoles.grant!(@user, :basic, by: @sender)
    token = PasswordlessToken.issue!(user: @user)
    PasswordlessMailer.sign_in(token, token: token.token, invite: true, sender: @sender, bulk: @bulk).deliver_later
    token
  end
end
