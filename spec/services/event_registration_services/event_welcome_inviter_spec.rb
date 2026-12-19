require "rails_helper"

RSpec.describe EventRegistrationServices::EventWelcomeInviter do
  let!(:sender) { create(:user, :admin) }
  let(:event) { create(:event, facilitator_training: true) }

  def registration_for(person)
    create(:event_registration, event: event, registrant: person)
  end

  def call(registration, **options)
    described_class.call(event_registration: registration, sender: sender, **options)
  end

  it "creates an account and sends a token-free welcome email" do
    person = create(:person, :without_user, email: "newbie@example.com")
    registration = registration_for(person)

    expect { call(registration) }.to change { person.reload.user }.from(nil)
      .and have_enqueued_mail(WelcomeMailer, :training)
      .and change(PasswordlessToken, :count).by(0)
  end

  it "grants basic access and records the welcome on the registration" do
    person = create(:person, :without_user, email: "newbie@example.com")
    registration = registration_for(person)

    expect { call(registration) }.to change {
      Notification.where(noticeable: registration, kind: "welcome_instructions").count
    }.by(1)

    expect(person.reload.user.has_role?(:basic)).to be(true)
    expect(registration.reload.welcome_sent_at).to be_present
  end

  it "does not record the welcome on the user" do
    person = create(:person, :without_user, email: "newbie@example.com")
    registration = registration_for(person)

    expect { call(registration) }.not_to change {
      Notification.where(noticeable_type: "User", kind: "welcome_instructions").count
    }
  end

  it "forwards the bulk flag to the notification" do
    person = create(:person, :without_user, email: "newbie@example.com")
    registration = registration_for(person)

    call(registration, bulk: true)

    expect(Notification.where(noticeable: registration, kind: "welcome_instructions").last.bulk).to be(true)
  end

  it "comps a first year of membership for a live facilitator training" do
    person = create(:person, :without_user, email: "newbie@example.com")
    registration = registration_for(person)

    expect { call(registration) }.to change { person.reload.memberships.count }.by(1)
  end

  it "does not comp an on-demand facilitator training" do
    event.update!(on_demand: true)
    person = create(:person, :without_user, email: "newbie@example.com")
    registration = registration_for(person)

    expect { call(registration) }.not_to change { person.reload.memberships.count }
  end

  it "does not comp a regular event" do
    event.update!(facilitator_training: false)
    person = create(:person, :without_user, email: "newbie@example.com")
    registration = registration_for(person)

    expect { call(registration) }.not_to change { person.reload.memberships.count }
  end

  it "welcomes an existing account without creating a second one" do
    person = create(:person, :without_access, email: "existing@example.com")
    registration = registration_for(person)
    existing = person.user

    expect { call(registration) }.not_to change(User, :count)
    expect(person.reload.user).to eq(existing)
    expect(existing.reload.has_role?(:basic)).to be(true)
  end

  it "does not welcome a revoked account" do
    person = create(:person, :without_access, email: "revoked@example.com")
    AccountRoles.grant!(person.user, :basic)
    AccountRoles.end!(person.user, :basic, reason: "revoked")
    registration = registration_for(person)

    result = call(registration)

    expect(result.invited).to be(false)
    expect(result.reason).to eq(:revoked)
    expect(person.reload.user.basic_access?).to be(false)
    expect(Notification.where(noticeable: registration, kind: "welcome_instructions")).to be_empty
    expect(registration.reload.welcome_sent_at).to be_nil
    expect(ActionMailer::Base.deliveries).to be_empty
  end

  it "skips a person with no email address" do
    person = create(:person, :without_user, email: nil, email_2: nil)
    registration = registration_for(person)

    result = call(registration)

    expect(result.invited).to be(false)
    expect(result.reason).to eq(:no_email)
    expect(ActionMailer::Base.deliveries).to be_empty
  end

  it "skips a person whose only address is the no-email placeholder" do
    person = create(:person, :without_user, email: PlaceholderEmail.first, email_2: nil)
    registration = registration_for(person)

    result = call(registration)

    expect(result.invited).to be(false)
    expect(result.reason).to eq(:no_email)
  end

  it "skips a person whose only address is the no-email placeholder in the secondary field" do
    person = create(:person, :without_user, email: nil, email_2: PlaceholderEmail.first)
    registration = registration_for(person)

    result = call(registration)

    expect(result.invited).to be(false)
    expect(result.reason).to eq(:no_email)
  end
end
