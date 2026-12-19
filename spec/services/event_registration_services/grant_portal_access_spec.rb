require "rails_helper"

RSpec.describe EventRegistrationServices::GrantPortalAccess do
  def call(person, by: nil)
    described_class.call(person: person, by: by)
  end

  it "creates a user account and grants basic access" do
    person = create(:person, :without_user, email: "new@example.com")

    expect { @result = call(person) }.to change(User, :count).by(1)

    expect(@result.status).to eq(:granted)
    expect(person.reload.user.basic_access?).to be(true)
  end

  it "is a no-op when the account already has basic access" do
    person = create(:person, email: "existing@example.com")
    AccountRoles.grant!(person.user, :basic)

    expect { @result = call(person) }.not_to change(User, :count)
    expect(@result.status).to eq(:already_has_access)
  end

  it "does not grant a revoked account" do
    person = create(:person, email: "revoked@example.com")
    AccountRoles.grant!(person.user, :basic)
    AccountRoles.end!(person.user, :basic, reason: "revoked")

    expect(call(person).status).to eq(:revoked)
    expect(person.user.reload.basic_access?).to be(false)
  end

  it "does not grant a locked account" do
    person = create(:person, :without_access, email: "locked@example.com")
    person.user.update!(locked_at: Time.current)

    expect(call(person).status).to eq(:locked)
    expect(person.user.reload.basic_access?).to be(false)
  end

  it "does not grant an inactive account" do
    person = create(:person, :without_access, email: "inactive@example.com")
    person.user.update!(inactive: true)

    expect(call(person).status).to eq(:inactive)
    expect(person.user.reload.basic_access?).to be(false)
  end

  it "does not create a second user for an email owned by another person" do
    person = create(:person, :without_user, email: "shared@example.com")
    other_person = create(:person, :without_user)
    other_user = create(:user, email: "shared@example.com", person: other_person)

    expect { @result = call(person) }.not_to change(User, :count)

    expect(@result.status).to eq(:email_taken)
    expect(@result.existing_user).to eq(other_user)
  end

  it "returns :no_email when the person has no email" do
    person = create(:person, :without_user, email: nil)

    expect { @result = call(person) }.not_to change(User, :count)
    expect(@result.status).to eq(:no_email)
  end

  it "treats a placeholder email as no email" do
    person = create(:person, :without_user, email: PlaceholderEmail.first)
    user = User.new(email: PlaceholderEmail.first, password: "Password123!", password_confirmation: "Password123!",
                    confirmed_at: Time.current, person: person)
    user.save!(validate: false)

    expect { @result = call(person) }.not_to change(User, :count)
    expect(@result.status).to eq(:no_email)
    expect(user.reload.basic_access?).to be(false)
  end
end
