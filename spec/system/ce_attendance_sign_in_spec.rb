require "rails_helper"

RSpec.describe "CE attendance sign-in", type: :system do
  let(:event) do
    create(:event,
      ce_hours_offered: 6, ce_hours_cost_cents: 15_000,
      start_date: Time.zone.local(2026, 7, 23, 9, 0),
      end_date: Time.zone.local(2026, 7, 23, 16, 0),
      registration_close_date: Time.zone.local(2026, 7, 20, 9, 0))
  end
  let(:registration) { create(:event_registration, event: event) }

  before do
    travel_to Time.zone.local(2026, 7, 23, 10, 0)
    license = create(:professional_license, person: registration.registrant, number: "LIC123")
    ce = create(:continuing_education_registration, event_registration: registration,
      professional_license: license, hours: 6)
    create(:allocation, source: create(:payment), allocatable: ce, amount: ce.cost_cents)
  end

  after { travel_back }

  it "signs in through Turbo and lands on the attendance section" do
    visit registration_ce_path(registration.slug)
    page.execute_script("window.stayedOnPage = true")

    click_button "Sign in"

    expect(page).to have_content("Signed in at")
    expect(URI(page.current_url).fragment).to eq("attendance")
    expect(page.evaluate_script("window.stayedOnPage")).to be(true)
  end

  it "signs out through Turbo, also landing on the attendance section" do
    create(:event_attendance_time_entry, :open, event_registration: registration, signed_in_at: Time.current - 1.hour)
    visit registration_ce_path(registration.slug)
    page.execute_script("window.stayedOnPage = true")

    click_button "Sign out"

    expect(page).to have_content("Signed out")
    expect(URI(page.current_url).fragment).to eq("attendance")
    expect(page.evaluate_script("window.stayedOnPage")).to be(true)
  end
end
