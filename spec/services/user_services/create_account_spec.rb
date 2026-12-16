require "rails_helper"

RSpec.describe UserServices::CreateAccount do
  it "does not create an account on a placeholder address" do
    person = create(:person, :without_user, email: nil, email_2: PlaceholderEmail.first)

    expect { described_class.call(person: person) }.not_to change(User, :count)
  end
end
