FactoryBot.define do
  factory :quotable_item_quote do
    # Association: belongs_to :quote
    association :quote

    # Polymorphic association: belongs_to :quotable
    association :quotable, factory: :workshop_monthly_report
  end
end
