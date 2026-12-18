require "rails_helper"

RSpec.describe "Checked summary on the visibility filter", type: :system do
  let(:admin) { create(:user, :admin) }

  before do
    create(:community_news, :published, title: "Visible news", rhino_body: "content")
    sign_in admin
  end

  scenario "the button names what is checked and resets when filters are cleared" do
    visit community_news_index_path
    expect(page).to have_content("Visible news")

    button = find("#visibility-filter-button")
    expect(button).to have_text("Visibility")

    button.click
    check "Published"
    expect(button).to have_text("Published")

    check "Featured"
    expect(button).to have_text("Visibility")
    expect(button).to have_css("[data-collection-target='summaryCount']", text: "2")

    click_link "Clear filters"
    expect(button).to have_text("Visibility")
    expect(button).to have_no_css("[data-collection-target='summaryCount']", visible: :visible)
  end

  scenario "the button names filters already in the URL" do
    visit community_news_index_path(published: true)

    expect(find("#visibility-filter-button")).to have_text("Published")
  end

  scenario "the button counts several filters already in the URL" do
    visit community_news_index_path(published: true, featured: true)

    button = find("#visibility-filter-button")
    expect(button).to have_text("Visibility")
    expect(button).to have_css("[data-collection-target='summaryCount']", text: "2")
  end
end
