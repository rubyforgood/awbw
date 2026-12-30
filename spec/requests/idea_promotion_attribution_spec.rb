require "rails_helper"

# An idea belongs to whoever submitted it. The record promoted from it keeps that
# author, while its creator is the staff member who did the promoting.
RSpec.describe "Idea and promotion attribution", type: :request do
  let(:submitter) { create(:user, :member, :with_person) }
  let(:admin) { create(:user, :with_person, super_user: true) }
  let(:windows_type) { create(:windows_type) }
  let(:organization) { create(:organization) }
  let(:workshop) { create(:workshop) }

  def promoted_author_id(idea_param, idea, record_key)
    get public_send(:"new_#{record_key}_path", idea_param => idea.id)
    Capybara.string(response.body).find("select[name='#{record_key}[author_id]'] option[selected]").value.to_i
  end

  shared_examples "keeps the author and stamps each creator" do |idea_key, record_key|
    let(:idea_class) { idea_key.to_s.camelize.constantize }
    let(:record_class) { record_key.to_s.camelize.constantize }

    it "credits the submitter on both, with the submitter and then the admin as creator" do
      sign_in submitter
      post polymorphic_path(idea_class), params: { idea_key => idea_attributes }
      idea = idea_class.last
      expect(idea).to have_attributes(author: submitter.person, created_by: submitter)

      sign_in admin
      author_id = promoted_author_id(:"#{idea_key}_id", idea, record_key)
      post polymorphic_path(record_class),
           params: { record_key => record_attributes.merge("#{idea_key}_id": idea.id, author_id: author_id) }
      expect(record_class.last).to have_attributes(author: submitter.person, created_by: admin, idea_key => idea)
    end

    it "credits the idea's named author over whoever entered it" do
      author = create(:person)
      idea = create(idea_key, author: author, created_by: submitter)

      sign_in admin

      expect(promoted_author_id(:"#{idea_key}_id", idea, record_key)).to eq(author.id)
    end

    it "falls back to the idea's author when the promoting admin leaves the author blank" do
      idea = create(idea_key, author: submitter.person)
      sign_in admin

      post polymorphic_path(record_class),
           params: { record_key => record_attributes.merge("#{idea_key}_id": idea.id, author_id: "") }

      expect(record_class.last.author).to eq(submitter.person)
    end

    it "lets staff name a different author on the idea, when filing it and later" do
      first, second = create_pair(:person)
      sign_in admin

      post polymorphic_path(idea_class), params: { idea_key => idea_attributes.merge(author_id: first.id) }
      idea = idea_class.last
      expect(idea).to have_attributes(author: first, created_by: admin)

      get edit_polymorphic_path(idea)
      expect(Capybara.string(response.body)).to have_select("#{idea_key}[author_id]", selected: first.remote_search_label[:label])

      patch polymorphic_path(idea), params: { idea_key => idea_attributes.merge(author_id: second.id) }
      expect(idea.reload.author).to eq(second)
    end

    it "doesn't offer submitters the author picker" do
      sign_in submitter

      get new_polymorphic_path(idea_class)

      expect(response).to have_http_status(:ok)
      expect(Capybara.string(response.body)).not_to have_field("#{idea_key}[author_id]")
    end
  end

  describe "stories" do
    let(:idea_attributes) do
      { rhino_body: "<p>Body</p>", permission_given: "1", windows_type_id: windows_type.id, organization_id: organization.id }
    end
    let(:record_attributes) { { title: "Story", rhino_body: "<p>Body</p>", windows_type_id: windows_type.id } }

    it_behaves_like "keeps the author and stamps each creator", :story_idea, :story
  end

  describe "workshops" do
    let(:idea_attributes) { { title: "Idea", permission_given: "1", windows_type_id: windows_type.id } }
    let(:record_attributes) { { title: "Workshop", windows_type_id: windows_type.id, category_ids: [ "" ] } }

    it_behaves_like "keeps the author and stamps each creator", :workshop_idea, :workshop
  end

  describe "workshop variations" do
    let(:idea_attributes) do
      { name: "Idea", rhino_body: "<p>Body</p>", permission_given: "1", workshop_id: workshop.id,
        windows_type_id: windows_type.id, organization_id: organization.id }
    end
    let(:record_attributes) { { name: "Variation", rhino_body: "<p>Body</p>", workshop_id: workshop.id, windows_type_id: windows_type.id } }

    it_behaves_like "keeps the author and stamps each creator", :workshop_variation_idea, :workshop_variation
  end
end
