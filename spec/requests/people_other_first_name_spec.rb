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

    def row_for(label)
      Nokogiri::HTML(response.body).at_xpath("//div[contains(@class, 'mb-1') and normalize-space(text())='#{label}']/..").text.squish
    end

    it "takes the duplicate's name order when its other first name is the keeper's first name" do
      get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: duplicate.id)

      expect(row_for("First/preferred name")).to include("On merge: becomes the keeper's first name")
      expect(row_for("Other first name")).to include("On merge: becomes the keeper's other first name")
      expect(response.body).to include("On merge: becomes Jenny").and include("On merge: becomes Jennifer")

      post dedupe_perform_people_path, params: { person_to_keep_id: keep.id, person_to_delete_id: duplicate.id }

      expect(keep.reload).to have_attributes(first_name: "Jenny", legal_first_name: "Jennifer")
    end

    it "keeps the keeper's name order when the two records disagree" do
      keep.update!(legal_first_name: "Jenny")

      post dedupe_perform_people_path, params: { person_to_keep_id: keep.id, person_to_delete_id: duplicate.id }

      expect(keep.reload).to have_attributes(first_name: "Jennifer", legal_first_name: "Jenny")
    end

    it "saves a duplicate's different first name in the keeper's empty other first name" do
      plain_duplicate = create(:person, user: nil, first_name: "Jenny", last_name: "Rivera", email: "plain@example.test")

      get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: plain_duplicate.id)

      expect(row_for("First/preferred name")).to include("On merge: saved to Other first name")
      expect(row_for("First/preferred name")).not_to include("Will be dropped")
      expect(response.body).to include("On merge: becomes Jenny")

      post dedupe_perform_people_path, params: { person_to_keep_id: keep.id, person_to_delete_id: plain_duplicate.id }

      expect(keep.reload).to have_attributes(first_name: "Jennifer", legal_first_name: "Jenny")
    end

    it "fills the keeper's other first name from the duplicate's own before its first name" do
      dupe = create(:person, user: nil, first_name: "Jenny", legal_first_name: "Jenna", last_name: "Rivera", email: "jenna@example.test")

      get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: dupe.id)

      expect(row_for("First/preferred name")).to include("Will be dropped")
      expect(row_for("Other first name")).to include("Fills the keeper")

      post dedupe_perform_people_path, params: { person_to_keep_id: keep.id, person_to_delete_id: dupe.id }

      expect(keep.reload.legal_first_name).to eq("Jenna")
    end

    it "drops a duplicate's different first name when the keeper's other first name is taken" do
      keep.update!(legal_first_name: "Jen")
      plain_duplicate = create(:person, user: nil, first_name: "Jenny", last_name: "Rivera", email: "plain@example.test")

      get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: plain_duplicate.id)

      expect(row_for("First/preferred name")).to include("Will be dropped")
      expect(response.body).not_to include("saved to Other first name")
    end

    it "marks names the keeper already holds, in either first name slot or any case, as matching" do
      keep.update!(legal_first_name: "Jenny")
      dupe = create(:person, user: nil, first_name: "Jenny", legal_first_name: "Jen", last_name: "Rivera", email: "jen@example.test")
      dupe.update_columns(first_name: "jenny", last_name: "rivera", legal_first_name: "JENNY")

      get dedupe_preview_people_path(person_to_keep_id: keep.id, person_to_delete_id: dupe.id)

      [ "First/preferred name", "Other first name", "Last name" ].each { |label| expect(row_for(label)).to include("Matches keeper") }
      expect(response.body).not_to include("Will be dropped")
    end

    it "keeps both when the keeper's first name changes in the merge" do
      post dedupe_perform_people_path, params: { person_to_keep_id: keep.id, person_to_delete_id: duplicate.id,
                                                 person_to_keep: { first_name: "Jenny", legal_first_name: "" } }

      expect(keep.reload).to have_attributes(first_name: "Jenny", legal_first_name: "Jennifer")
    end
  end
end
