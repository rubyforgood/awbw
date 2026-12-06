FactoryBot.define do
  factory :grant_period do
    association :grant, periods_count: 0
    amount_cents { 500_000 }
    funds_received_on { Date.current - 7 }
    funds_allocation_deadline { Date.current + 30 }
  end
end
