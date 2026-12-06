require "rails_helper"

RSpec.describe "Event registrants page on a narrow screen", type: :system do
  let(:admin) { create(:user, :with_person, super_user: true) }
  let(:event) { create(:event, :published) }

  before do
    create(:event_registration, event: event, registrant: admin.person)
    driven_by(:selenium_chrome_headless)
    @window_size = page.current_window.size
    page.current_window.resize_to(566, 900)
    sign_in(admin)
    visit registrants_event_path(event)
    expect(page).to have_css("table")
  end

  # The browser outlives this spec, so hand the next one back the window it had.
  after { page.current_window.resize_to(*@window_size) }

  it "keeps the page as wide as the window" do
    widths = page.evaluate_script("[ document.documentElement.scrollWidth, document.documentElement.clientWidth ]")

    expect(widths.first).to eq(widths.last)
  end

  it "keeps the icon sprite from taking up space above the navbar" do
    size = page.evaluate_script(<<~JS)
      (() => {
        const rect = document.querySelector("body > svg").getBoundingClientRect();
        return [ rect.width, rect.height ];
      })()
    JS

    expect(size).to eq([ 0, 0 ])
  end

  it "wraps the column toggles so every switch stays on screen" do
    overflowing = page.evaluate_script(<<~JS)
      [ ...document.querySelectorAll("[data-controller='column-toggle']") ]
        .filter(label => label.getBoundingClientRect().right > document.documentElement.clientWidth)
        .map(label => label.textContent.trim())
    JS

    expect(overflowing).to be_empty
  end
end
