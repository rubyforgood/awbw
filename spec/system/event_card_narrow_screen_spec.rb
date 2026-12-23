require "rails_helper"

RSpec.describe "Event card on a narrow screen", type: :system do
  let(:user) { create(:user, :with_person, time_zone: "Pacific Time (US & Canada)") }

  let(:event) do
    create(
      :event,
      :published,
      :publicly_visible,
      start_date: 12.days.from_now.change(hour: 18, min: 39),
      end_date: 14.days.from_now.change(hour: 20, min: 39)
    )
  end

  let!(:registration) do
    create(:event_registration, event: event, registrant: user.person)
  end

  before do
    driven_by(:selenium_chrome_headless)
    @window_size = page.current_window.size
    page.current_window.resize_to(1024, 900)
    sign_in(user)
    visit events_path
  end

  after { page.current_window.resize_to(*@window_size) }

  it "prevents the ticket button from overlapping the event time" do
    within("#card_event_#{event.id}") do
      expect(page).to have_link(href: registration_ticket_path(registration.slug))
    end

    overlapping = page.evaluate_script(<<~JS, "card_event_#{event.id}", registration_ticket_path(registration.slug))
      ((cardId, ticketPath) => {
        const card = document.getElementById(cardId);
        const time = card.querySelector("span.text-gray-500");
        const ticket = card.querySelector(`a[href="${ticketPath}"]`);
        const range = document.createRange();
        range.selectNodeContents(time);
        const button = ticket.getBoundingClientRect();

        return [...range.getClientRects()].some(rect =>
          rect.left < button.right &&
          rect.right > button.left &&
          rect.top < button.bottom &&
          rect.bottom > button.top
        );
      })(arguments[0], arguments[1])
    JS

    expect(overlapping).to be(false)
  end
end
