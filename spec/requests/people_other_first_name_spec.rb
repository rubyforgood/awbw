require "rails_helper"

RSpec.describe "Person other first name", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:person) { create(:person, user: nil, first_name: "Jennifer", last_name: "Rivera") }
  let(:match_error) { "Other first name matches the first name. To keep both, change the first name in the same save" }

  before { sign_in admin }

  it "keeps both when the first name moves into other first name in one save" do
    patch person_path(person), params: { person: { first_name: "Jenny", legal_first_name: "Jennifer" } }

    expect(person.reload).to have_attributes(first_name: "Jenny", legal_first_name: "Jennifer")
  end

  it "refuses to save an other first name that matches the first name" do
    patch person_path(person), params: { person: { legal_first_name: "jennifer ", pronouns: "she/her" } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include(match_error)
    expect(person.reload).to have_attributes(legal_first_name: nil, pronouns: nil)
  end

  it "refuses to change the first name to match the other first name" do
    person.update!(first_name: "Jenny", legal_first_name: "Jennifer")

    patch person_path(person), params: { person: { first_name: "Jennifer", legal_first_name: "Jennifer" } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(person.reload.first_name).to eq("Jenny")
  end

  it "refuses a new person whose two first names match" do
    expect {
      post people_path, params: { skip_duplicate_check: "1",
                                  person: { first_name: "Jennifer", legal_first_name: "Jennifer", last_name: "Rivera" } }
    }.not_to change(Person, :count)

    expect(response.body).to include(match_error)
  end

  describe "merging people" do
    let(:keep) { create(:person, user: nil, first_name: "Jennifer", last_name: "Rivera", email: "keep@example.test") }
    let(:duplicate) do
      create(:person, user: nil, first_name: "Jenny", legal_first_name: "Jennifer", last_name: "Rivera", email: "dupe@example.test")
    end

    it "warns on the preview that a matching other first name won't be kept" do
      get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: duplicate.id)

      expect(response.body).to include("matches the keeper&#39;s first name, so it won&#39;t be kept")
    end

    it "tells staff where to put a duplicate's different first name to keep it" do
      plain_duplicate = create(:person, user: nil, first_name: "Jenny", last_name: "Rivera", email: "plain@example.test")

      get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: plain_duplicate.id)

      expect(response.body).to include("won&#39;t be kept. To keep it, type it into the keeper&#39;s other first name")
    end

    it "keeps both when the keeper's first name changes in the merge" do
      post dedupe_perform_people_path, params: { person_to_keep_id: keep.id, person_to_delete_id: duplicate.id,
                                                 person_to_keep: { first_name: "Jenny", legal_first_name: "" } }

      expect(keep.reload).to have_attributes(first_name: "Jenny", legal_first_name: "Jennifer")
    end
  end
end
