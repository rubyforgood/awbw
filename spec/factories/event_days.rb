FactoryBot.define do
  factory :event_day do
    association :event
    day_number { 1 }
    starts_at { event.start_date }
    ends_at { event.start_date + 7.hours }
  end
end
