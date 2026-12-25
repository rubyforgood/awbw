class AccountRoles
  def self.grant!(user, role, on: nil, by: nil)
    new(user, role, on: on, by: by).grant!
  end

  def self.end!(user, role, reason:, on: nil, by: nil)
    new(user, role, on: on, by: by).end!(reason: reason)
  end

  def initialize(user, role, on: nil, by: nil)
    @user_id = user.is_a?(User) ? user.id : user
    @role = role.to_s
    @on = on
    @by = by
  end

  def grant!
    user = nil
    role = nil
    access_granted = false
    role_granted = false

    User.transaction do
      user = User.lock.find(@user_id)
      role = user.roles.active.find_by(role: @role, roleable: @on)
      newly_granted = role.nil?
      role ||= user.roles.create!(role: @role, roleable: @on, granted_at: Time.current, created_by: @by, updated_by: @by)

      access_granted = @role == "basic" ? newly_granted : ensure_basic!(user)
      role_granted = newly_granted && @role != "basic"
    end

    user.track_auth_event("auth.access_granted") if access_granted
    user.track_auth_event("auth.role_granted", role: @role) if role_granted
    role
  end

  def end!(reason:)
    user = nil
    role = nil

    User.transaction do
      user = User.lock.find(@user_id)
      unless @role == "basic" && user.higher_access?
        role = user.roles.active.find_by(role: @role, roleable: @on)
        role&.update!(ended_at: Time.current, ended_reason: reason, ended_by: @by, updated_by: @by)
      end
    end

    user.track_auth_event("auth.access_revoked") if role && @role == "basic"
    user.track_auth_event("auth.role_revoked", role: @role) if role && @role != "basic"
    role
  end

  private

  def ensure_basic!(user)
    return false if user.roles.active.exists?(role: "basic", roleable: nil)

    user.roles.create!(role: "basic", granted_at: Time.current, created_by: @by, updated_by: @by)
    true
  end
end
