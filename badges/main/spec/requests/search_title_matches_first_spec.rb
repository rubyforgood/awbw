require "rails_helper"

RSpec.describe "Keyword searches list title matches first", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:query) { "quilting" }

  before { sign_in admin }

  # The exact title sorts after the partial match under each page's default order.
  def expect_exact_first(exact_title, partial_title)
    expect(response).to have_http_status(:ok)
    expect(response.body.index(exact_title)).to be < response.body.index(partial_title)
  end

  def frame(id) = { "Turbo-Frame" => id }

  it "ranks stories" do
    create(:story, title: "A quilting circle")
    create(:story, title: "Quilting", created_at: 1.year.ago)
    get stories_url(query: query), headers: frame("stories_results")
    expect_exact_first("Quilting", "A quilting circle")
  end

  it "ranks community news" do
    create(:community_news, title: "A quilting circle")
    create(:community_news, title: "Quilting", created_at: 1.year.ago)
    get community_news_index_url(query: query), headers: frame("community_news_results")
    expect_exact_first("Quilting", "A quilting circle")
  end

  it "ranks resources" do
    create(:resource, title: "A quilting circle", kind: "Handout")
    create(:resource, title: "Quilting", kind: "Handout", created_at: 1.year.ago)
    get resources_url(query: query), headers: frame("resources_results")
    expect_exact_first("Quilting", "A quilting circle")
  end

  it "ranks workshops" do
    create(:workshop, :published, title: "A quilting circle")
    create(:workshop, :published, title: "Quilting")
    get workshops_url(query: query), headers: frame("workshops_results")
    expect_exact_first("Quilting", "A quilting circle")
  end

  it "ranks workshop variations" do
    workshop = create(:workshop, :published)
    create(:workshop_variation, workshop: workshop, name: "A quilting circle")
    create(:workshop_variation, workshop: workshop, name: "Quilting", created_at: 1.year.ago)
    get workshop_variations_url(query: query), headers: frame("workshop_variations_results")
    expect_exact_first("Quilting", "A quilting circle")
  end

  it "ranks organizations" do
    create(:organization, name: "A quilting circle")
    create(:organization, name: "Quilting")
    get organizations_url(query: query), headers: frame("organizations_results")
    expect_exact_first("Quilting", "A quilting circle")
  end

  it "ranks events" do
    create(:event, title: "A quilting circle", start_date: 20.days.from_now, end_date: 21.days.from_now)
    create(:event, title: "Quilting")
    get events_url(query: query)
    expect_exact_first("Quilting", "A quilting circle")
  end

  it "ranks video recordings" do
    create(:video_recording, title: "A quilting circle", position: 1, is_instructional: false)
    create(:video_recording, title: "Quilting", position: 2, is_instructional: false)
    get video_recordings_url(search: query), headers: frame("video_recordings_results")
    expect_exact_first("Quilting", "A quilting circle")
  end

  it "ranks features" do
    create(:feature, name: "A quilting circle", released_on: Date.new(2026, 9, 1))
    create(:feature, name: "Quilting", released_on: Date.new(2026, 8, 1))
    get features_url(query: query, direction: "desc"), headers: frame("features_results")
    expect_exact_first("Quilting", "A quilting circle")
  end

  it "ranks FAQs" do
    create(:faq, question: "A quilting circle?", position: 1)
    create(:faq, question: "Quilting", position: 2)
    get faqs_url(query: query)
    expect_exact_first("Quilting", "A quilting circle")
  end

  it "ranks story ideas" do
    partial = create(:story_idea, title: "A quilting circle")
    exact = create(:story_idea, title: "Quilting", created_at: 1.year.ago)
    get story_ideas_url(query: query)
    expect_exact_first("#{story_idea_path(exact)}\"", "#{story_idea_path(partial)}\"")
  end

  it "ranks workshop variation ideas" do
    create(:workshop_variation_idea, name: "A quilting circle")
    create(:workshop_variation_idea, name: "Quilting", created_at: 1.year.ago)
    get workshop_variation_ideas_url(query: query)
    expect_exact_first("Quilting", "A quilting circle")
  end

  it "keeps a column sort the user chose" do
    create(:story, title: "A quilting circle")
    create(:story, title: "Quilting", created_at: 1.year.ago)
    get stories_url(query: query, sort: "created_at", direction: "desc"), headers: frame("stories_results")
    expect(response.body.index("A quilting circle")).to be < response.body.index("Quilting")
  end
end
