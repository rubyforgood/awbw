FactoryBot.define do
  factory :role do
    association :user
    role { "member" }
    granted_at { Time.current }
  end
end
