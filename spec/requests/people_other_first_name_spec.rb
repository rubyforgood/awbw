require "rails_helper"

RSpec.describe "Person other first name", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:person) { create(:person, user: nil, first_name: "Jennifer", last_name: "Rivera") }

  before { sign_in admin }

  it "keeps both when the first name moves into other first name in one save" do
    patch person_path(person), params: { person: { first_name: "Jenny", legal_first_name: "Jennifer" } }

    expect(person.reload).to have_attributes(first_name: "Jenny", legal_first_name: "Jennifer")
  end

  it "never leaves the two fields matching" do
    patch person_path(person), params: { person: { legal_first_name: "jennifer " } }

    expect(person.reload.legal_first_name).to be_nil
  end
end
