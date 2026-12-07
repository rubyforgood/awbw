# Event index state seeds (dev-only) - run on their own via `rake db:seed:event_index_states`,
# or as part of `rake db:seed:dev`. Creates one event per events-index card state so every
# state can be checked as a logged-out visitor, as Amy (facilitator) and as Umberto (admin).
# Dates are relative to today and refreshed on every re-seed.

puts "Creating events for every events-index card state…"

admin_user = User.find_by(email: "umberto.user@example.com")
viewer_people = [ admin_user, User.find_by(email: "amy.user@example.com") ].filter_map(&:person)
registration_form = Form.standalone.find_by(name: "Training Registration Form") || Form.standalone.find_by(role: "registration")

upcoming = ->(days) { { start_date: days.days.from_now.change(hour: 17), end_date: days.days.from_now.change(hour: 19) } }
past = ->(ago) { { start_date: ago.ago.change(hour: 17), end_date: ago.ago.change(hour: 19), registration_close_date: (ago + 1.week).ago } }

states = [
  # Open for registration, public.
  { title: "Winter Watercolor Workshop", published: true, publicly_visible: true,
    **upcoming.(12), registration_close_date: 10.days.from_now },
  # Open, signed-in users only.
  { title: "Facilitator Peer Studio", published: true, publicly_visible: false,
    **upcoming.(14), registration_close_date: 12.days.from_now },
  # Open, Amy and Umberto registered.
  { title: "New Year Intentions Collage", published: true, publicly_visible: true,
    **upcoming.(20), registration_close_date: 18.days.from_now, register_viewers: true },
  # Registration closed, still upcoming.
  { title: "Holiday Collage Session", published: true, publicly_visible: true,
    **upcoming.(4), registration_close_date: 1.day.ago },
  # Registration closed, Amy and Umberto registered.
  { title: "Winter Solstice Art Circle", published: true, publicly_visible: true,
    **upcoming.(9), registration_close_date: 2.days.ago, register_viewers: true },
  # Ended recently.
  { title: "Autumn Community Art Night", published: true, publicly_visible: true, **past.(3.weeks) },
  # Ended, Amy and Umberto still "Registered" (shows the unreconciled chip to admins).
  { title: "Summer Community Art Night", published: true, publicly_visible: true,
    **past.(5.months), register_viewers: true },
  # Ended over 12 months ago (admin archive list only).
  { title: "Spring Art Retreat", published: true, publicly_visible: true, **past.(2.years) },
  # Draft (admin archive list only).
  { title: "Summer Art Retreat", published: false, publicly_visible: true,
    **upcoming.(60), registration_close_date: 50.days.from_now }
]

states.each do |attrs|
  register_viewers = attrs.delete(:register_viewers)
  event = Event.find_or_create_by!(title: attrs[:title]) do |e|
    e.description = "Sample event showing one events-index card state (seed demo)."
    e.rhino_description = e.description
    e.created_by = admin_user
    e.start_date = attrs[:start_date]
    e.end_date = attrs[:end_date]
  end
  event.update!(attrs.except(:title).merge(cost_cents: 0, public_registration_enabled: registration_form.present?))
  EventForm.find_or_create_by!(event: event, role: "registration") { |ef| ef.form = registration_form } if registration_form
  BuiltinCallouts.seed(event)

  next unless register_viewers

  viewer_people.each do |person|
    registration = EventRegistration.find_or_initialize_by(event: event, registrant: person)
    registration.status = "registered"
    registration.save!
  end
end
