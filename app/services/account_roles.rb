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
    User.transaction do
      user = User.lock.find(@user_id)
      role = user.roles.find_by(role: @role, roleable: @on)

      if role.nil?
        user.roles.create!(role: @role, roleable: @on, granted_at: Time.current, created_by: @by, updated_by: @by)
      elsif role.ended_at?
        role.update!(granted_at: Time.current, ended_at: nil, ended_reason: nil, ended_by: nil, updated_by: @by)
        role
      else
        role
      end
    end
  end

  def end!(reason:)
    User.transaction do
      user = User.lock.find(@user_id)
      role = user.roles.active.find_by(role: @role, roleable: @on)
      role&.update!(ended_at: Time.current, ended_reason: reason, ended_by: @by, updated_by: @by)
      role
    end
  end
end
