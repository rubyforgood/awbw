class GrantAndNotify
  Result = Data.define(:status, :user, :notification) do
    def sent? = status.in?(%i[sent created restored])

    def message
      email = user&.unconfirmed_email.presence || user&.email

      case status
      when :created then "Account created and sign-in link sent to #{email}."
      when :restored then "Access restored and sign-in link sent to #{email}."
      when :sent then "Sign-in link sent to #{email}."
      when :inactive then "#{email} is inactive — reactivate it before sending a sign-in link."
      when :locked then "#{email} is locked — unlock it before sending a sign-in link."
      when :no_email then "Add an email address before sending a sign-in link."
      when :email_taken then "That email belongs to another account."
      else "A sign-in link could not be sent."
      end
    end
  end

  def self.call(user: nil, person: nil, sender: nil, bulk: false)
    new(user:, person:, sender:, bulk:).call
  end

  def initialize(user: nil, person: nil, sender: nil, bulk: false)
    @user = user
    @person = person
    @sender = sender
    @bulk = bulk
  end

  def call
    person = @person || @user&.person
    if @user.nil? && person && person.user.nil? && email_missing?(person.preferred_email)
      return Result.new(status: :no_email, user: nil, notification: nil)
    end

    user = resolve_user(person)
    return Result.new(status: :no_user, user: nil, notification: nil) unless user

    recipient = user.unconfirmed_email.presence || user.email
    return Result.new(status: :no_email, user:, notification: nil) if email_missing?(recipient)
    return Result.new(status: :inactive, user:, notification: nil) if user.inactive?
    return Result.new(status: :locked, user:, notification: nil) if user.locked_at.present?

    if user.unconfirmed_email.present? && User.where(email: recipient).where.not(id: user.id).exists?
      return Result.new(status: :email_taken, user:, notification: nil)
    end

    restored = user.basic_revoked_at.present?
    AccountRoles.grant!(user, :basic, by: @sender)

    token = PasswordlessToken.issue!(user:)
    notification = record_instructions(user, recipient)
    PasswordlessMailer.sign_in(
      token,
      token: token.token,
      admin_initiated: true,
      recipient:,
      notification:
    ).deliver_later

    Result.new(status: outcome_status(restored:), user:, notification:)
  end

  private

  def resolve_user(person)
    return @user if @user

    person&.user || create_user(person)
  end

  def email_missing?(email)
    email.blank? || PlaceholderEmail.match?(email)
  end

  def create_user(person)
    return unless person

    @created = true
    UserServices::CreateAccount.call(person:, created_by: @sender)
  end

  def outcome_status(restored:)
    return :created if @created
    return :restored if restored

    :sent
  end

  def record_instructions(user, recipient)
    NotificationServices::CreateNotification.call(
      noticeable: user,
      person: user.person,
      recipient_role: :person,
      recipient_email: recipient,
      kind: "sign_in_instructions",
      notification_type: 1,
      sender: @sender,
      bulk: @bulk,
      deliver: false
    )
  end
end
