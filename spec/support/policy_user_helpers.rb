module PolicyUserHelpers
  def basic_user(**attrs)
    build_stubbed(:user, **attrs).tap do |user|
      allow(user).to receive(:basic_access?).and_return(true)
    end
  end

  def member_user(**attrs)
    basic_user(**attrs).tap do |user|
      allow(user).to receive(:has_role?).and_return(false)
      allow(user).to receive(:has_role?).with(:member).and_return(true)
      allow(user).to receive(:paid_member?).and_return(false)
    end
  end

  def persisted_basic_user(*traits, **attrs)
    create(:user, :invited, *traits, **attrs)
  end

  def persisted_member_user(*traits, **attrs)
    persisted_basic_user(*traits, **attrs).tap { |user| AccountRoles.grant!(user, :member) }
  end
end

RSpec.configure do |config|
  config.include PolicyUserHelpers, type: :policy
end
