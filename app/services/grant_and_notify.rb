class GrantAndNotify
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
    notification = record_invitation
    PasswordlessMailer.sign_in(
      token,
      token: token.token,
      invite: true,
      sender: @sender,
      bulk: @bulk,
      notification: notification
    ).deliver_later
    token
  end

  private

  def record_invitation
    NotificationServices::CreateNotification.call(
      noticeable: @user,
      person: @user.person,
      recipient_role: :person,
      recipient_email: @user.email,
      kind: "welcome_instructions",
      notification_type: 1,
      sender: @sender,
      bulk: @bulk,
      deliver: false
    )
  end
end
