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

  scenario "a long chip name stays on one line" do
    long = create(:sector, name: "Restorative/Transformative Justice and Community Healing", published: true)
    page.driver.browser.manage.window.resize_to(1100, 900)

    visit people_path(sector_ids: [ long.id ])

    chip = find(".ts-wrapper .item", text: /Restorative/)
    line_height = page.evaluate_script("parseFloat(getComputedStyle(arguments[0]).lineHeight)", chip)
    chip_height = page.evaluate_script("arguments[0].getBoundingClientRect().height", chip)

    expect(chip_height).to eq(line_height)
    expect(chip).to have_css(".remove", visible: true)
  end
end
