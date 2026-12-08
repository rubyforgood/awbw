# Resource seeds (dev-only) - run on their own via `rake db:seed:resources`, or as
# part of `rake db:seed:dev`.

# Faker is installed but not auto-required on staging, where the app runs as
# RAILS_ENV=production and Bundler.require only loads the production group.
require "faker"

puts "Creating Resources…"
10.times do |i|
  kind = Resource::PUBLISHED_KINDS.sample

  visibility = if i < 3
    { published: true, featured: true }
  elsif i < 6
    { published: true, publicly_visible: true, publicly_featured: true }
  else
    { published: [ true, true, false ].sample, featured: [ true, false ].sample,
      publicly_visible: [ true, false ].sample, publicly_featured: [ true, false ].sample }
  end

  resource_body = Faker::Lorem.paragraph(sentence_count: 8)
  Resource.where(title: Faker::Book.title).first_or_create!(
    body: resource_body,
    rhino_body: resource_body,
    author: [ Person.all.sample, nil, nil ].sample,
    author_credit_preference: AuthorCreditable::AUTHOR_CREDIT_PREFERENCES.sample,
    legacy_author_name: [ Faker::Name.name, nil, nil ].sample,
    agency: [ Faker::Company.name, nil ].sample,
    kind: kind,
    url: [ "https://example.com/resource/#{SecureRandom.hex(4)}", nil ].sample,
    inactive: false,
    legacy: [ true, false, false ].sample,
    legacy_id: rand(1000..9999),
    position: rand(1..50),
    windows_type_id: WindowsType.all.sample&.id,
    created_by_id: User.all.sample&.id,
    created_at: Time.current - rand(20..120).days,
    updated_at: Time.current - rand(1..40).days,
    **visibility
  )
end

# A legacy kind=Resource record. The form only offers an unsearchable kind to a
# record that already has it, so this gives dev something to see that case on.
puts "Creating a legacy kind=Resource record…"
legacy_body = "A legacy resource still filed under the old catch-all Resource kind."
Resource.where(title: "Legacy Resource-Kind Example").first_or_create!(
  body: legacy_body,
  rhino_body: legacy_body,
  kind: "Resource",
  inactive: false,
  legacy: true,
  published: true,
  created_by_id: User.all.sample&.id
)

# Hidden resources: publicly accessible by direct link, but excluded from
# non-admin portal searches/listings (hidden_from_search). Each ships with a
# downloadable PDF stored under db/seeds/dev/files.
puts "Creating hidden Resources…"
hidden_resources = [
  {
    title: "AWBW Training Workshop Worksheets",
    role: "training_workshop_worksheets",
    body: "Printable worksheets used in AWBW training workshops, including the Touchstone Journey exercise.",
    filename: "awbw_training_workshop_worksheets.pdf"
  },
  {
    title: "AHA Moments",
    role: "aha_moments",
    body: "A facilitation worksheet for capturing insights and reflections during AWBW art workshops.",
    filename: "aha_moments.pdf"
  },
  {
    title: "2-Day AWBW Facilitator Training Worksheets & Handouts",
    role: "training_handouts",
    body: "The complete packet of worksheets and handouts for the 2-day AWBW Facilitator Training.",
    filename: "two_day_training_worksheets_and_handouts.pdf"
  },
  {
    title: "Inviting and Responding to Participants' Sharing",
    role: "participant_sharing_guide",
    body: "Guidance for holding space and responding to participant sharing in breakout rooms.",
    filename: "inviting_and_responding_to_sharing.pdf"
  },
  {
    title: "Letter to Supervisors",
    role: "supervisor_letter",
    body: "A letter trainees can share with supervisors to request release time for the training.",
    filename: "letter_to_supervisors.pdf",
    kind: "Form"
  },
  {
    title: "W-9",
    role: "w9",
    body: "AWBW's W-9 tax form for trainees' records.",
    filename: "w9.pdf",
    kind: "Form"
  }
]

hidden_resources.each do |attrs|
  resource = Resource.where(title: attrs[:title]).first_or_create!(
    role: attrs[:role],
    body: attrs[:body],
    rhino_body: attrs[:body],
    agency: "A Window Between Worlds",
    kind: attrs.fetch(:kind, "Handout"),
    inactive: false,
    published: true,
    publicly_visible: true,
    hidden_from_search: true,
    created_by_id: User.all.sample&.id,
    created_at: Time.current - rand(0..2).days
  )

  next if resource.downloadable_asset&.file&.attached?

  asset = resource.downloadable_asset || resource.build_downloadable_asset
  asset.file.attach(
    io: File.open(Rails.root.join("db/seeds/dev/files", attrs[:filename])),
    filename: attrs[:filename],
    content_type: "application/pdf"
  )
  asset.save!
end

# Sample certificate artwork to try on the Resource roles preview pages. Left
# unconnected so the slots keep their built-in design until an admin picks one.
# The signatures are fake names in a script font — never real signatures.
puts "Creating sample certificate artwork Resources…"
[
  { title: "Sample certificate frame — teal", filename: "sample_certificate_frame_teal.png" },
  { title: "Sample certificate frame — purple and gold", filename: "sample_certificate_frame_purple_gold.png" },
  { title: "Sample training signatures", filename: "sample_training_signatures.png" },
  { title: "Sample CE signature", filename: "sample_ce_signature.png" }
].each do |attrs|
  resource = Resource.where(title: attrs[:title]).first_or_create!(
    kind: "Handout",
    published: true,
    hidden_from_search: true,
    created_by_id: User.all.sample&.id
  )
  next if resource.primary_asset&.file&.attached?

  asset = resource.primary_asset || resource.build_primary_asset
  asset.file.attach(
    io: File.open(Rails.root.join("db/seeds/dev/files", attrs[:filename])),
    filename: attrs[:filename],
    content_type: "image/png"
  )
  asset.save!
end

# The training-topic resources the survey clarity questions fan out over. In prod
# these already exist; locally we create minimal records so the seeded links form.
puts "Creating survey clarity topic resources…"
SurveyFormSeeder::FANOUT_RESOURCES.flat_map { |entry| entry[:resources] }.uniq.each do |title|
  Resource.where(title: title).first_or_create!(kind: "Handout", published: true,
    created_by_id: User.all.sample&.id)
end
SurveyFormSeeder.new.link_fanout_resources

# Link AWBW's W-9 to every paid event's payment callout so registrants can
# download it from the payment page before paying (they often need it to register
# AWBW as a vendor first). The payment callout materializes in events_management,
# which seeds before this file creates the W-9, so the link is healed here.
# Idempotent: skips a callout that already carries the W-9.
puts "Linking the W-9 to paid events' payment callouts…"
w9 = Resource.for_role("w9")
if w9
  Event.where("cost_cents > ?", 0).find_each do |paid_event|
    payment = paid_event.registration_ticket_callouts.find_by(builtin_key: "payment")
    next unless payment
    next if payment.resources.exists?(id: w9.id)
    payment.registration_ticket_callout_resources.create!(
      resource: w9, subtitle: "AWBW's W-9 tax form for your records"
    )
  end
end

# A mention is the only thing connecting a resource and a workshop, so seed one
# each way to fill the resource page's "Workshops" panel. Writing the attachment
# into the body is what creates the mention row, via ActionText::RichText's
# before_save hook.
puts "Connecting resources and workshops through Rhino mentions…"
mention = ->(rich_text, record) do
  next if rich_text.persisted? && rich_text.mentions_for(record.class).include?(record)

  attachment = %(<action-text-attachment sgid="#{record.attachable_sgid}" content-type="#{record.attachable_content_type}"></action-text-attachment>)
  existing_html = rich_text.body ? rich_text.body.to_html : ""
  rich_text.update!(body: "#{existing_html}<p>See #{attachment}</p>")
end

mentioning_workshop = Workshop.find_by(title: "Comfort Journals")
mentioned_workshop = Workshop.find_by(title: "Watercolor Windows")
mentioned_resource, mentioning_resource = Resource.published.searchable.order(:id).first(2)

if mentioning_workshop && mentioned_resource
  mention.call(mentioning_workshop.rhino_materials, mentioned_resource)
end

if mentioned_workshop && mentioning_resource
  mention.call(mentioning_resource.rhino_body, mentioned_workshop)
end
