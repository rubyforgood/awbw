# Standalone public forms (dev-only).
#
# Forms not connected to any event, published at their public pretty URL
# (/f/:slug), each with a few submissions + answers — so the public endpoint,
# the form editor's "Public form" card, and the form submissions index (where
# these appear as role: "public", event-less) all have real data to eyeball.
# Includes the collaboration agreement scenario forms (all Form::AGREEMENT_ROLES).
#
# Idempotent throughout: forms are looked up by slug, submissions by (form,
# person), answers skipped when already present.

puts "Creating standalone public forms…"

public_forms = [
  {
    slug: "volunteer-interest",
    name: "Volunteer interest",
    header: "Interested in volunteering with A Window Between Worlds? Tell us a little about yourself.",
    questions: [
      { name: "Why do you want to volunteer with us?", answer_type: :free_form_input_paragraph },
      { name: "What days are you generally available?", answer_type: :free_form_input_one_line },
      { name: "How familiar are you with AWBW's workshop approach?", answer_type: :slider }
    ],
    submissions: [
      { first_name: "Dana", last_name: "Volunteer", email: "dana.volunteer@example.com",
        answers: [ "I run art workshops for teens and want to bring AWBW's approach to my community.",
                   "Weekday evenings and Saturdays", "85" ] },
      { first_name: "Emil", last_name: "Helper", email: "emil.helper@example.com",
        answers: [ "I'm a retired social worker looking to give back.", "Weekday mornings", "40" ] }
    ]
  },
  {
    slug: "general-inquiry",
    name: "General inquiry",
    header: "Have a question for our team? Send it our way and we'll get back to you.",
    questions: [
      { name: "Your message", answer_type: :free_form_input_paragraph }
    ],
    submissions: [
      { first_name: "Priya", last_name: "Question", email: "priya.question@example.com",
        answers: [ "Do you offer facilitator training in the Pacific Northwest?" ] },
      { first_name: "Sam", last_name: "Inquiry", email: "sam.inquiry@example.com",
        answers: [ "How can our shelter partner with AWBW?" ] },
      { first_name: "Alex", last_name: "Reachout", email: "alex.reachout@example.com",
        answers: [ "Requesting a media kit for an upcoming article." ] }
    ]
  }
]

public_forms.each do |spec|
  form = Form.standalone.find_by(slug: spec[:slug])
  unless form
    form = FormBuilderService.new(name: spec[:name], sections: %i[person_identifier]).call
    form.update!(slug: spec[:slug], published: true, header: spec[:header])
  end

  question_fields = spec[:questions].map do |question|
    form.form_fields.find_by(name: question[:name]) ||
      form.form_fields.create!(name: question[:name], answer_type: question[:answer_type], status: :active)
  end

  spec[:submissions].each do |data|
    person = Person.find_or_create_by!(email: data[:email]) do |p|
      p.first_name = data[:first_name]
      p.last_name = data[:last_name]
    end

    submission = FormSubmission.find_or_create_by!(form: form, person: person, role: "public")

    identity = {
      "first_name" => data[:first_name],
      "last_name" => data[:last_name],
      "primary_email" => data[:email]
    }
    question_answers = question_fields.zip(data[:answers]).to_h

    identity.each do |identifier, value|
      field = form.form_fields.find_by(field_identifier: identifier)
      next unless field
      next if submission.form_answers.where(form_field: field).any?
      submission.form_answers.create!(form_field: field, submitted_answer: value,
                                      question_name_when_answered: field.name)
    end

    question_answers.each do |field, value|
      next if value.blank? || submission.form_answers.where(form_field: field).any?
      submission.form_answers.create!(form_field: field, submitted_answer: value,
                                      question_name_when_answered: field.name)
    end
  end
end

# The collaboration agreement scenario forms (on-demand is a standalone
# registration-role form; reinstatement is its own role), each publicly
# fillable with one submission — so the per-scenario counting, the person-page
# "send link" buttons, and the submission processing panel (affiliations,
# portal invite) all have data to eyeball. The reinstatement submitter carries
# a lapsed affiliation so the panel shows something to reconcile.
puts "Creating collaboration agreement scenario forms…"

active_status = OrganizationStatus.find_by!(name: "Active")

agreement_forms = [
  {
    role: "registration",
    slug: "collab-agreement-on-demand",
    name: "Collaboration agreement (on-demand training)",
    header: "You've completed the on-demand facilitator training — sign the collaboration agreement to become an active AWBW facilitator.",
    submitter: { first_name: "Nadia", last_name: "Newtrained", email: "nadia.newtrained@example.com",
                 organization: "Harbor Family Shelter", position: "Youth Program Coordinator" }
  },
  {
    role: "reinstatement",
    slug: "collab-agreement-reinstatement",
    name: "Collaboration agreement (reinstatement)",
    header: "Welcome back! Sign the collaboration agreement to be reinstated as an active AWBW facilitator.",
    submitter: { first_name: "Rey", last_name: "Returning", email: "rey.returning@example.com",
                 organization: "Harbor Family Shelter", position: "Clinical Supervisor",
                 prior_affiliation: { organization: "Harbor Family Shelter", ended_on: Date.new(2024, 6, 30) } }
  }
]

write_agreement_answers = lambda do |form, person, data|
  submission = FormSubmission.find_or_create_by!(form: form, person: person, role: "public")
  answers = {
    "first_name" => data[:first_name],
    "last_name" => data[:last_name],
    "primary_email" => data[:email],
    "organization_name" => data[:organization],
    "organization_position" => data[:position]
  }
  answers.each do |identifier, value|
    field = form.form_fields.find_by(field_identifier: identifier)
    next unless field
    next if submission.form_answers.where(form_field: field).any?
    submission.form_answers.create!(form_field: field, submitted_answer: value,
                                    question_name_when_answered: field.name)
  end
end

agreement_forms.each do |spec|
  form = Form.standalone.find_by(slug: spec[:slug])
  unless form
    form = FormBuilderService.new(name: spec[:name], sections: %i[person_identifier person_contact_info consent]).call
  end
  form.update!(slug: spec[:slug], published: true, role: spec[:role], header: spec[:header], name: spec[:name])

  data = spec[:submitter]
  person = Person.find_or_create_by!(email: data[:email]) do |p|
    p.first_name = data[:first_name]
    p.last_name = data[:last_name]
  end

  if (prior = data[:prior_affiliation])
    organization = Organization.find_or_create_by!(name: prior[:organization]) do |org|
      org.organization_status = active_status
    end
    person.affiliations.find_or_create_by!(organization: organization, type: Affiliation::TYPE_FACILITATOR) do |affiliation|
      affiliation.start_date = Date.new(2022, 3, 1)
      affiliation.end_date = prior[:ended_on]
    end
  end

  write_agreement_answers.call(form, person, data)
end

# A returning facilitator who never lapsed: an open Facilitator affiliation and a job
# under an old title at the submitted org, a job elsewhere, and a deactivated, locked
# login. Linking the org ends the old rows and starts new ones; the panel flags the login.
renewing = { first_name: "Rosa", last_name: "Renewing", email: "rosa.renewing@example.com",
             organization: "Harbor Family Shelter", position: "Program Director" }
renewing_person = Person.find_or_create_by!(email: renewing[:email]) do |p|
  p.first_name = renewing[:first_name]
  p.last_name = renewing[:last_name]
end
harbor = Organization.find_or_create_by!(name: renewing[:organization]) { |org| org.organization_status = active_status }
northside = Organization.find_or_create_by!(name: "Northside Community Services") { |org| org.organization_status = active_status }
unless renewing_person.affiliations.exists?
  renewing_person.affiliations.create!(organization: harbor, type: Affiliation::TYPE_FACILITATOR, start_date: Date.new(2021, 3, 1))
  renewing_person.affiliations.create!(organization: harbor, type: Affiliation::TYPE_JOB, title: "Counselor")
  renewing_person.affiliations.create!(organization: northside, type: Affiliation::TYPE_JOB, title: "Volunteer")
end
User.find_or_create_by!(email: renewing[:email]) do |user|
  user.password = "password"
  user.confirmed_at = 2.years.ago
  user.person = renewing_person
  user.inactive = true
  user.locked_at = 1.year.ago
end
write_agreement_answers.call(Form.standalone.find_by!(slug: "collab-agreement-reinstatement"), renewing_person, renewing)
