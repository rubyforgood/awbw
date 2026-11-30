FactoryBot.define do
  factory :scholarship do
    association :recipient, factory: :person
    amount_cents { 1000 }
    tasks_completed { false }

    # Specs name the grant; the scholarship draws from its latest period.
    transient do
      grant { nil }
    end
    grant_period { grant&.grant_periods&.first }
  end
end
