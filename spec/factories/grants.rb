FactoryBot.define do
  factory :grant do
    name { "Healing Arts Scholarship Fund" }
    association :funder, factory: :organization
    eligibility_criteria { "Must be a current facilitator\nMust serve a partner organization" }
    tasks { "Submit application form\nComplete intake interview" }

    # The grant's first period. Pass periods_count: 0 for a grant with none.
    transient do
      categories { [] }
      sectors { [] }
      amount_cents { 500_000 }
      funds_allocation_deadline { Date.current + 30 }
      funds_received_on { Date.current - 7 }
      periods_count { 1 }
    end

    after(:build) do |grant, evaluator|
      if evaluator.periods_count.positive?
        grant.grant_periods.build(amount_cents: evaluator.amount_cents,
                                  funds_allocation_deadline: evaluator.funds_allocation_deadline,
                                  funds_received_on: evaluator.funds_received_on)
      end
    end

    after(:create) do |grant, evaluator|
      evaluator.sectors.each { |sector| grant.sectors << sector unless grant.sectors.include?(sector) }
      evaluator.categories.each { |category| grant.categories << category unless grant.categories.include?(category) }
    end

    trait :donated_by_person do
      association :funder, factory: :person
    end

    trait :planned_giving do
      planned_giving { true }
    end

    trait :in_memoriam do
      planned_giving { true }
      in_memoriam { true }
    end
  end
end
