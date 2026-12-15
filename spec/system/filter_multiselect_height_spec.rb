require "rails_helper"

RSpec.describe "Filter multiselect height", type: :system do
  let(:admin) { create(:user, :admin) }
  let!(:sector) { create(:sector, name: "Health", published: true) }

  before { sign_in admin }

  scenario "a selected chip keeps the field as tall as its text-input neighbors" do
    visit people_path(sector_ids: [ sector.id ])

    expect(page).to have_css(".ts-wrapper.has-items .item", text: "Health")

    heights = page.evaluate_script(<<~JS)
      [ document.querySelector("#name_email").getBoundingClientRect().height,
        document.querySelector("#sector_ids").closest("div").querySelector(".ts-wrapper").getBoundingClientRect().height ]
    JS

    expect(heights.last).to eq(heights.first)
  end
end
