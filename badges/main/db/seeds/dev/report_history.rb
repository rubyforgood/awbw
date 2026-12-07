# Event-reports history (dev-only) — run on its own via `rake db:seed:report_history`,
# or as part of `rake db:seed:dev`. Trainings and non-training events across last year
# and this year, each with a mix of attendance outcomes and linked organizations, so the
# reports hub's Attendance filter, New vs returning attendees and Program status cards
# all have something to show:
#   * First-timers and returnees, including one who attended only a non-training event
#     before, and one whose earlier training was a no-show (a first-timer when counting
#     Attended, a returnee when counting All outcomes).
#   * Organizations that read New, Ongoing (facilitator still active) and Reinstated
#     (facilitator affiliation ended before the next training).
# Idempotent: events are keyed on title, people on email, and a registration's outcome
# is only set when it's first created.

puts "Creating event-report history (trainings and other events, last year and this year)…"

this_year = Date.current.year
last_year = this_year - 1
admin_user = User.find_by(email: "umberto.user@example.com")

person_for = lambda do |n|
  Person.find_or_create_by!(email: "report.history.#{n}@seed.example.com") do |person|
    person.first_name = Faker::Name.first_name
    person.last_name = Faker::Name.last_name
  end
end

org_for = lambda do |n|
  Organization.find_or_create_by!(name: "Report Demo Program #{n}")
end

event_for = lambda do |title, abbreviation, start_date, training:|
  event = Event.find_or_create_by!(title: title) do |record|
    record.start_date = start_date
    record.end_date = start_date + 1.day
    record.cost_cents = training ? 30_000 : 0
    record.created_by = admin_user
  end
  event.update!(abbreviation: abbreviation, start_date: start_date, end_date: start_date + 1.day,
                facilitator_training: training, published: true, public_registration_enabled: false)
  event
end

# Registers the person through their organization, then sets the outcome. Marking a
# training attended mints the org's facilitator affiliation, as it does in the app.
register = lambda do |event, person_number, status, org: person_number|
  person = person_for.(person_number)
  registration = EventRegistration.find_or_initialize_by(event: event, registrant: person)
  next registration if registration.persisted?

  registration.status = "registered"
  registration.save!
  registration.event_registration_organizations.create!(organization: org_for.(org))
  next registration if status == "registered"

  registration.skip_cancellation_emails = true
  registration.update!(status: status)
  registration
end

spring_training = event_for.("Report demo: Spring facilitator training #{last_year}", "RDS#{last_year % 100}",
                             Date.new(last_year, 4, 15), training: true)
art_night = event_for.("Report demo: Community art night #{last_year}", "RDA#{last_year % 100}",
                       Date.new(last_year, 6, 5), training: false)
fall_training = event_for.("Report demo: Fall facilitator training #{last_year}", "RDF#{last_year % 100}",
                           Date.new(last_year, 9, 20), training: true)
winter_training = event_for.("Report demo: Winter facilitator training #{this_year}", "RDW#{this_year % 100}",
                             Date.new(this_year, 2, 10), training: true)
open_studio = event_for.("Report demo: Open studio #{this_year}", "RDO#{this_year % 100}",
                         Date.new(this_year, 5, 3), training: false)
summer_training = event_for.("Report demo: Summer facilitator training #{this_year}", "RDU#{this_year % 100}",
                             Date.new(this_year, 7, 12), training: true)

# Last year: a first cohort, with a no-show and a cancellation.
[ [ 1, "attended" ], [ 2, "attended" ], [ 3, "attended" ], [ 4, "attended" ],
  [ 5, "no_show" ], [ 6, "cancelled" ] ].each { |n, status| register.(spring_training, n, status) }

[ [ 16, "attended" ], [ 18, "attended" ], [ 19, "no_show" ], [ 20, "cancelled" ] ]
  .each { |n, status| register.(art_night, n, status) }

# Person 1 comes back while still facilitating (their org reads Ongoing).
[ [ 1, "attended" ], [ 7, "attended" ], [ 8, "attended" ], [ 9, "incomplete_attendance" ], [ 10, "no_show" ] ]
  .each { |n, status| register.(fall_training, n, status) }

# Person 3's program stops facilitating at the end of last year, so it reads Reinstated
# when they return this summer.
spring_three = EventRegistration.find_by(event: spring_training, registrant: person_for.(3))
spring_three&.affiliations&.where(end_date: nil)&.each { |affiliation| affiliation.update!(end_date: Date.new(last_year, 12, 31)) }

# This year: returnees (2, and 5 after last year's no-show) alongside first-timers.
[ [ 2, "attended" ], [ 5, "attended" ], [ 11, "attended" ], [ 12, "attended" ], [ 13, "cancelled" ] ]
  .each { |n, status| register.(winter_training, n, status) }

[ [ 18, "attended" ], [ 21, "attended" ], [ 22, "incomplete_attendance" ] ]
  .each { |n, status| register.(open_studio, n, status) }

# Person 16 only came to last year's art night before, so they return without a
# facilitator history.
[ [ 3, "attended" ], [ 14, "attended" ], [ 15, "attended" ], [ 16, "attended" ], [ 17, "no_show" ] ]
  .each { |n, status| register.(summer_training, n, status) }
