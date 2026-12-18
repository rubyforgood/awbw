require "rails_helper"

RSpec.describe "Visibility filter button", type: :request do
  before { sign_in create(:user, :admin) }

  {
    "resources" => -> { resources_path },
    "stories" => -> { stories_path },
    "community news" => -> { community_news_index_path },
    "FAQs" => -> { faqs_path },
    "videos" => -> { video_recordings_path }
  }.each do |page_name, path|
    it "names the filter on the #{page_name} index" do
      get instance_exec(&path)

      button = Nokogiri::HTML(response.body).at_css("#visibility-filter-button")
      expect(button.text.squish).to eq("Visibility")
    end
  end
end
