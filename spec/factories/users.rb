FactoryBot.define do
  factory :user do
    email { Faker::Internet.unique.email }
    password { "MyString" }

    # CONFIRMABLE
    confirmed_at { Time.current } # note that new users in db have confirmed_at set to nil,
    # but for testing convenience we set it to current time here.
    # Use the :unconfirmed trait to create unconfirmed users.

    # LOCKABLE
    locked_at { nil }
    failed_attempts { 0 }

    # TRACKABLE
    sign_in_count { 0 }

    # address { "MyString" }
    # address2 { "MyString" }
    # city { "MyString" }
    # city2 { "MyString" }
    # state { "MyString" }
    # state2 { "MyString" }
    # zip { "MyString" }
    # zip2 { "MyString" }
    # phone { "MyString" }
    # phone2 { "MyString" }
    # phone3 { "MyString" }
    # birthday { "2025-10-25" }
    # best_time_to_call { "MyString" }
    # comment { "MyText" }
    # notes { "MyText" }
    # confirmed { false }
    # published { true }
    # legacy { false }
    # legacy_id { 1 }
    # super_user { false }
    # person_id { "" }
    # created_by_id { 1 }
    # updated_by_id { 1 }
    # reset_password_token { "MyString" }
    # reset_password_sent_at { "2025-10-25 22:57:35" }
    # remember_created_at { "2025-10-25 22:57:35" }
    # sign_in_count { 1 }
    # current_sign_in_at { "2025-10-25 22:57:35" }
    # current_sign_in_ip { "MyString" }
    # last_sign_in_at { "2025-10-25 22:57:35" }
    # last_sign_in_ip { "MyString" }
    # avatar_file_name { "MyString" }
    # avatar_content_type { "MyString" }
    # avatar_file_size { 1 }
    # avatar_updated_at { "2025-10-25 22:57:35" }
    # subscribecode { "MyString" }

    trait :unconfirmed do
      confirmed_at { nil }
    end

    trait :locked do
      locked_at { Time.current }
    end

    # A signed-in account is always basic (sign-in requires it), so every
    # created user gets the account floor unless it opts out with :no_basic.
    transient do
      grant_basic { true }
    end

    after(:create) do |user, context|
      next unless context.grant_basic

      # Insert the role directly so test setup writes no auth.access_granted event.
      user.roles.create!(role: "basic", granted_at: Time.current)
    end

    trait :no_basic do
      grant_basic { false }
    end

    trait :invited do
      # The account floor is now granted by default; kept for existing call sites.
      grant_basic { true }
    end

    trait :member do
      after(:create) { |user| AccountRoles.grant!(user, :member) }
    end

    trait :admin do
      super_user { true }
    end

    trait :with_person do
      person { association :person, user: instance }
    end

    # Holds an active facilitator affiliation, which is what opens other people's
    # and organizations' profiles outside production.
    trait :facilitator do
      with_person
      after(:create) { |user| create(:affiliation, :facilitator, person: user.person) }
    end

    trait :orphaned_reports do
      email { "orphaned_reports@awbw.org" }
      super_user { true }
    end
  end
end
