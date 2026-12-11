require "rails_helper"

RSpec.describe "Per-day times on event edit", type: :system do
  let(:admin) { create(:user, :with_person, :admin) }
  let(:pacific) { ActiveSupport::TimeZone[Event::PROGRAM_ZONE] }
  let(:event) { create(:event, start_date: pacific.local(2026, 7, 23, 9), end_date: pacific.local(2026, 7, 24, 16)) }

  before { sign_in admin }

  it "reveals a row per day and saves each day's times" do
    visit edit_event_path(event)
    expect(page).to have_field("event[event_days_attributes][1][start_time]", visible: :hidden)

    check "Set different times for each day"
    expect(page).to have_field("event[start_date_time]", visible: :hidden)
    fill_in "event[event_days_attributes][1][start_time]", with: "10:00AM"
    fill_in "event[event_days_attributes][1][end_time]", with: "01:00PM"
    if ENV["SCREENSHOT"]
      page.current_window.resize_to(1280, 1100)
      page.execute_script("document.getElementById('event_details').scrollIntoView()")
      page.save_screenshot(Rails.root.join(".context/event-daily-times.png").to_s)
    end
    click_button "Save", match: :first

    expect(page).to have_current_path(dashboard_event_path(event))
    expect(event.reload.event_days.last.ends_at).to eq(pacific.local(2026, 7, 24, 13))
  end
end
