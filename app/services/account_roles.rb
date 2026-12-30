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

    User.transaction do
      user = User.lock.find(@user_id)
      role = user.roles.find_by(role: @role, roleable: @on)
      newly_granted = role.nil? || role.ended_at?

      if role.nil?
        role = user.roles.create!(role: @role, roleable: @on, granted_at: Time.current, created_by: @by, updated_by: @by)
      elsif role.ended_at?
        role.update!(granted_at: Time.current, ended_at: nil, ended_reason: nil, ended_by: nil, updated_by: @by)
      end

      access_granted = @role == "basic" ? newly_granted : ensure_basic!(user)
    end

    user.track_auth_event("auth.access_granted") if access_granted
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
    role
  end

  private

  def ensure_basic!(user)
    basic = user.roles.find_by(role: "basic", roleable: nil)

    if basic.nil?
      user.roles.create!(role: "basic", granted_at: Time.current, created_by: @by, updated_by: @by)
      true
    elsif basic.ended_at?
      basic.update!(granted_at: Time.current, ended_at: nil, ended_reason: nil, ended_by: nil, updated_by: @by)
      true
    else
      false
    end
  end
end
