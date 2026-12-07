FactoryBot.define do
  factory :workshop_monthly_report do
    association :created_by, factory: :user
    association :organization
    association :windows_type
    date { Date.today }
  end
end
