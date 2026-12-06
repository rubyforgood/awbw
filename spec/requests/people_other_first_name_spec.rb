require "rails_helper"

RSpec.describe "Person other first name", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:person) { create(:person, user: nil, first_name: "Jennifer", last_name: "Rivera") }

  before { sign_in admin }

  it "keeps an other first name typed to match the current first name" do
    patch person_path(person), params: { person: { legal_first_name: "Jennifer" } }

    expect(person.reload.legal_first_name).to eq("Jennifer")
  end

  it "keeps it when the first name changes to a nickname in a later save" do
    patch person_path(person), params: { person: { legal_first_name: "Jennifer" } }
    patch person_path(person), params: { person: { first_name: "Jenny" } }

    expect(person.reload).to have_attributes(first_name: "Jenny", legal_first_name: "Jennifer")
  end
end
