require "rails_helper"

RSpec.describe EventRegistrationImporter do
  let(:event) { create(:event, facilitator_training: true) }
  let(:csv_path) { Rails.root.join("spec/fixtures/files/event_registrants_import.csv").to_s }

  before do
    create(:organization, name: "Sample Org")
    build_registration_form(event)
  end

  def build_registration_form(event)
    form = create(:form, name: "Registration form")
    create(:event_form, event: event, form: form, role: "registration")
    %w[first_name last_name primary_email organization_name].each do |identifier|
      create(:form_field, form: form, field_identifier: identifier)
    end
    form
  end

  def import(dry_run:)
    described_class.call(file_path: csv_path, event: event, dry_run: dry_run)
  end

  describe ".importable?" do
    it "is true once the event has a registration form with an org field" do
      expect(described_class.importable?(event)).to be(true)
    end

    it "is false for an event without a registration form" do
      expect(described_class.importable?(create(:event))).to be(false)
    end
  end

  describe "counting (dry run)" do
    subject(:result) { import(dry_run: true) }

    it "processes every non-blank row" do
      expect(result.rows_processed).to eq(5)
    end

    it "counts a would-be-created person for each unmatched row" do
      expect(result.people_created).to eq(3)
    end

    it "skips the duplicate and the incomplete rows" do
      expect(result.skipped.size).to eq(2)
    end

    it "splits matched vs unmatched organizations" do
      expect(result.organizations_linked).to eq(2)
      expect(result.organizations_to_reconcile).to eq(1)
    end

    it "counts the rows carrying a payment and their total" do
      expect(result.payments_recorded).to eq(2)
      expect(result.payments_amount_cents).to eq(1599)
    end

    it "counts the discount that comps an underpaid row" do
      expect(result.discounts_recorded).to eq(1)
      expect(result.discounts_amount_cents).to eq(599)
    end

    it "writes nothing" do
      expect { import(dry_run: true) }.not_to change(Person, :count)
      expect { import(dry_run: true) }.not_to change(FormSubmission, :count)
      expect { import(dry_run: true) }.not_to change(Payment, :count)
      expect { import(dry_run: true) }.not_to change(Discount, :count)
      expect { import(dry_run: true) }.not_to change(Allocation, :count)
    end
  end

  describe "person matching parity" do
    it "matches on email + last name + first name, tolerating a legal-name swap" do
      create(:person, first_name: "Jordan", last_name: "Rivera", email: "jordan.rivera@example.org")
      result = import(dry_run: true)
      expect(result.people_matched).to eq(1)
      expect(result.people_created).to eq(2)
    end

    it "does not match when only the email and last name agree but the first name differs" do
      create(:person, first_name: "Different", last_name: "Rivera", email: "jordan.rivera@example.org")
      result = import(dry_run: true)
      expect(result.people_matched).to eq(0)
      expect(result.people_created).to eq(3)
    end
  end

  describe "the real import" do
    it "creates people and attended registrations" do
      expect { import(dry_run: false) }
        .to change(Person, :count).by(3)
        .and change { event.event_registrations.count }.by(3)

      expect(event.event_registrations.pluck(:status).uniq).to eq([ "attended" ])
    end

    it "simulates a registration form submission with the row's answers" do
      import(dry_run: false)
      person = Person.find_by(email: "casey.rivera@example.org")
      submission = person.form_submissions.find_by(event: event, role: "registration")

      expect(submission).to be_present
      answers = submission.form_answers.joins(:form_field).pluck("form_fields.field_identifier", :submitted_answer).to_h
      expect(answers).to include(
        "last_name" => "Rivera",
        "primary_email" => "casey.rivera@example.org",
        "organization_name" => "Unknown Org LLC"
      )
    end

    it "links a matched organization to the registration" do
      import(dry_run: false)
      registration = registration_for("jordan.rivera@example.org")
      expect(registration.organizations.pluck(:name)).to eq([ "Sample Org" ])
    end

    it "mints a facilitator affiliation for a matched org on a training event" do
      import(dry_run: false)
      person = Person.find_by(email: "jordan.rivera@example.org")
      affiliation = person.affiliations.find_by(type: Affiliation::TYPE_FACILITATOR)
      expect(affiliation.organization.name).to eq("Sample Org")
    end

    it "leaves an unmatched org for reconciliation — answer stored, nothing linked" do
      import(dry_run: false)
      registration = registration_for("casey.rivera@example.org")
      expect(registration.organizations).to be_empty
      expect(EventRegistration.organization_linking_status("pending", event)).to include(registration)
    end

    it "does not create the unmatched organization" do
      expect { import(dry_run: false) }.not_to change { Organization.where(name: "Unknown Org LLC").count }
    end

    it "does not duplicate a person already in the system" do
      create(:person, first_name: "Jordan", last_name: "Rivera", email: "jordan.rivera@example.org")
      expect { import(dry_run: false) }.to change(Person, :count).by(2)
    end

    it "attributes new people to the importing admin" do
      admin = create(:user)
      described_class.call(file_path: csv_path, event: event, import_user: admin, dry_run: false)
      expect(Person.find_by(email: "morgan.quinn@example.org").created_by).to eq(admin)
    end

    it "promotes an existing non-attended registration to attended" do
      person = create(:person, first_name: "Jordan", last_name: "Rivera", email: "jordan.rivera@example.org")
      registration = create(:event_registration, event: event, registrant: person, status: "registered")

      result = import(dry_run: false)

      expect(registration.reload.status).to eq("attended")
      expect(result.registrations_updated).to eq(1)
    end

    it "marks its own submission as imported" do
      import(dry_run: false)
      submission = Person.find_by(email: "morgan.quinn@example.org").form_submissions.find_by(event: event, role: "registration")
      expect(submission.metadata).to include("imported_from")
    end

    it "adds its own submission alongside a real registrant's, leaving theirs untouched" do
      person = create(:person, first_name: "Jordan", last_name: "Rivera", email: "jordan.rivera@example.org")
      create(:event_registration, event: event, registrant: person, status: "registered")
      real = FormSubmission.create!(person: person, form: event.registration_form, event: event, role: "registration")

      expect { import(dry_run: false) }
        .to change { person.form_submissions.where(event: event, role: "registration").count }.by(1)
      expect(real.reload.form_answers).to be_empty
      expect(real.reload.metadata).to be_blank
    end

    it "is idempotent — re-running does not pile up submissions" do
      import(dry_run: false)
      expect { import(dry_run: false) }.not_to change(FormSubmission, :count)
    end

    context "on a non-facilitator-training event" do
      let(:event) { create(:event, facilitator_training: false) }

      it "links the org but mints no facilitator affiliation" do
        import(dry_run: false)
        person = Person.find_by(email: "jordan.rivera@example.org")
        expect(registration_for("jordan.rivera@example.org").organizations.pluck(:name)).to eq([ "Sample Org" ])
        expect(person.affiliations.where(type: Affiliation::TYPE_FACILITATOR)).to be_empty
      end
    end
  end

  describe "payments" do
    it "records the payment actually paid and marks the registration paid in full" do
      import(dry_run: false)
      registration = registration_for("jordan.rivera@example.org")

      expect(registration).to be_paid_in_full
      expect(registration).to be_payment_received
      allocation = registration.allocations.find_by(source_type: "Payment")
      expect(allocation.amount).to eq(500)
      expect(allocation.source).to be_a(CashPayment)
    end

    it "comps the unpaid remainder with a discount so a partial payment reads as paid" do
      import(dry_run: false)
      registration = registration_for("jordan.rivera@example.org")
      discount_allocation = registration.allocations.find_by(source_type: "Discount")

      expect(discount_allocation.amount).to eq(599)
      expect(registration.allocations_sum).to eq(1099)
    end

    it "creates no discount when the payment covers the full cost" do
      import(dry_run: false)
      registration = registration_for("casey.rivera@example.org")

      expect(registration.allocations.where(source_type: "Discount")).to be_empty
      expect(registration.allocations.find_by(source_type: "Payment").amount).to eq(1099)
    end

    it "uses the check number for a check-type row" do
      import(dry_run: false)
      registration = registration_for("casey.rivera@example.org")
      payment = registration.allocations.find_by(source_type: "Payment").source

      expect(payment).to be_a(CheckPayment)
      expect(payment.check_number).to eq("12345")
    end

    it "records no payment or discount for a row without an amount" do
      import(dry_run: false)
      registration = registration_for("morgan.quinn@example.org")
      expect(registration.allocations).to be_empty
    end

    it "creates one payment per paying row and a discount only for the underpaid one" do
      expect { import(dry_run: false) }
        .to change(Payment, :count).by(2)
        .and change(Discount, :count).by(1)
    end

    it "stamps the payment as imported and scoped to the event" do
      import(dry_run: false)
      payment = registration_for("jordan.rivera@example.org").allocations.find_by(source_type: "Payment").source
      expect(payment.metadata).to include("imported_from", "event_id" => event.id)
    end

    it "reports the payments and discounts recorded" do
      result = import(dry_run: false)
      expect(result.payments_recorded).to eq(2)
      expect(result.payments_amount_cents).to eq(1599)
      expect(result.discounts_recorded).to eq(1)
      expect(result.discounts_amount_cents).to eq(599)
    end

    it "is idempotent — re-running adds no duplicate payments, discounts, or allocations" do
      import(dry_run: false)
      expect { import(dry_run: false) }.not_to change(Payment, :count)
      expect { import(dry_run: false) }.not_to change(Discount, :count)
      expect { import(dry_run: false) }.not_to change(Allocation, :count)
    end

    context "on a free event" do
      let(:event) { create(:event, cost_cents: 0, facilitator_training: true) }

      it "ignores the amount, recording no payment or discount" do
        expect { import(dry_run: false) }.not_to change(Payment, :count)
        expect { import(dry_run: false) }.not_to change(Discount, :count)
        expect(registration_for("jordan.rivera@example.org").allocations).to be_empty
      end
    end
  end

  describe "with the extended columns" do
    let(:event) { create(:event, facilitator_training: true, start_date: 3.days.ago, end_date: 1.day.ago) }

    def import_rows(*rows, dry_run: false, grants: {})
      file = Tempfile.new([ "registrants", ".csv" ])
      file.write(CSV.generate { |csv| rows.each { |row| csv << row } })
      file.close
      described_class.call(file_path: file.path, event: event, dry_run: dry_run, grants: grants)
    ensure
      file&.unlink
    end

    def registration_of(person)
      event.event_registrations.find_by(registrant: person)
    end

    describe "status" do
      it "defaults a blank status to attended and marks every day complete" do
        import_rows(%w[FirstName LastName EMail Status], %w[Pat Example pat@example.org] + [ "" ])
        registration = registration_of(Person.find_by(email: "pat@example.org"))

        expect(registration.status).to eq("attended")
        expect(registration.completed_day_count).to eq(event.day_count)
      end

      it "takes the status column, matching labels loosely" do
        import_rows(%w[FirstName LastName EMail Status], [ "Pat", "Example", "pat@example.org", "No show" ])

        expect(registration_of(Person.find_by(email: "pat@example.org")).status).to eq("no_show")
      end

      it "skips a row whose status it can't read" do
        result = import_rows(%w[FirstName LastName EMail Status], %w[Pat Example pat@example.org Maybe])

        expect(result.skipped.map(&:skipped_reason)).to eq([ "unknown status “Maybe”" ])
      end

      it "derives the status from the day columns when no status is given" do
        import_rows([ "FirstName", "LastName", "EMail", "Day 1", "Day 2", "Day 3" ], %w[Pat Example pat@example.org Yes No Yes])
        registration = registration_of(Person.find_by(email: "pat@example.org"))

        expect(registration.status).to eq("incomplete_attendance")
        expect([ registration.completed_day_1, registration.completed_day_2, registration.completed_day_3 ]).to eq([ true, false, true ])
      end

      it "keeps a cancelled registration and comments what the sheet said" do
        person = create(:person, first_name: "Pat", last_name: "Example", email: "pat@example.org")
        cancelled = create(:event_registration, event: event, registrant: person, status: "cancelled")

        result = import_rows(%w[FirstName LastName EMail], %w[Pat Example pat@example.org])

        expect(event.event_registrations.where(registrant: person).pluck(:status)).to eq([ "cancelled" ])
        expect(result.registrations_kept).to eq(1)
        expect(cancelled.comments.sole.body).to eq("Imported sheet said “Attended”; kept this registration's “Cancelled”.")
      end

      it "never walks an attended registration back to the sheet's lesser status" do
        person = create(:person, first_name: "Pat", last_name: "Example", email: "pat@example.org")
        attended = create(:event_registration, event: event, registrant: person, status: "attended")

        import_rows(%w[FirstName LastName EMail Status], [ "Pat", "Example", "pat@example.org", "No show" ])

        expect(attended.reload.status).to eq("attended")
        expect(attended.comments.sole.body).to include("said “No show”", "kept this registration's “Attended”")
      end

      it "leaves the day columns off a registration that kept its own status" do
        person = create(:person, first_name: "Pat", last_name: "Example", email: "pat@example.org")
        no_show = create(:event_registration, event: event, registrant: person, status: "no_show")

        result = import_rows(%w[FirstName LastName EMail Status Day1 InvoiceRequested],
                             [ "Pat", "Example", "pat@example.org", "Attended", "Yes", "Yes" ])

        expect(no_show.reload).to have_attributes(status: "no_show", completed_day_1: false, invoice_requested: true)
        expect(result.rows.first.warnings).to include("Day columns not applied — the registration keeps its own status")
      end

      it "adds no second comment when the same sheet is imported again" do
        person = create(:person, first_name: "Pat", last_name: "Example", email: "pat@example.org")
        no_show = create(:event_registration, event: event, registrant: person, status: "no_show")

        2.times { import_rows(%w[FirstName LastName EMail], %w[Pat Example pat@example.org]) }

        expect(no_show.reload.status).to eq("no_show")
        expect(no_show.comments.count).to eq(1)
      end

      it "applies the sheet's status to a registration still only registered" do
        person = create(:person, first_name: "Pat", last_name: "Example", email: "pat@example.org")
        registration = create(:event_registration, event: event, registrant: person, status: "registered")

        result = import_rows(%w[FirstName LastName EMail Status], %w[Pat Example pat@example.org Attended])

        expect(registration.reload.status).to eq("attended")
        expect(registration.comments).to be_empty
        expect(result.registrations_updated).to eq(1)
      end

      it "records a cancellation on an active registration without emailing anyone" do
        person = create(:person, first_name: "Pat", last_name: "Example", email: "pat@example.org")
        registration = create(:event_registration, event: event, registrant: person, status: "registered")

        expect {
          import_rows(%w[FirstName LastName EMail Status], %w[Pat Example pat@example.org Cancelled])
        }.not_to change(Notification, :count)
        expect(registration.reload.status).to eq("cancelled")
      end

      it "imports a row standing for several people and says so on the registration" do
        result = import_rows(%w[FirstName LastName EMail NoOfPersons], %w[Pat Example pat@example.org 3])
        registration = registration_of(Person.find_by(email: "pat@example.org"))

        expect(registration).to be_present
        expect(registration.comments.pluck(:body)).to include(
          "Imported sheet says this registration covers 3 people; only this one is named."
        )
        expect(result.rows.first.warnings.join).to include("Covers 3 people")
      end

      it "keeps the sheet's notes and comments on the registration" do
        import_rows(%w[FirstName LastName EMail Notes Comments],
                    [ "Pat", "Example", "pat@example.org", "Arrived late day 1", "Paid at the door" ])

        registration = registration_of(Person.find_by(email: "pat@example.org"))
        expect(registration.comments.pluck(:body)).to contain_exactly("Arrived late day 1", "Paid at the door")
      end

      it "credits the comments it writes to System, not the admin who ran the import" do
        admin = create(:user, :admin)
        Current.set(user: admin) do
          file = Tempfile.new([ "registrants", ".csv" ])
          file.write(CSV.generate do |csv|
            csv << %w[FirstName LastName EMail Notes]
            csv << [ "Pat", "Example", "pat@example.org", "Arrived late day 1" ]
          end)
          file.close
          described_class.call(file_path: file.path, event: event, import_user: admin)
        ensure
          file&.unlink
        end

        comment = registration_of(Person.find_by(email: "pat@example.org")).comments.sole
        expect(comment.created_by).to be_nil
        expect(comment.updated_by).to be_nil
      end

      it "sets the registration date from RegisteredOn" do
        import_rows(%w[FirstName LastName EMail RegisteredOn], %w[Pat Example pat@example.org 3/14/2024])

        expect(registration_of(Person.find_by(email: "pat@example.org")).created_at)
          .to eq(Date.new(2024, 3, 14).in_time_zone(Event::PROGRAM_ZONE))
      end

      it "records the day it was marked attended from CompletedOn" do
        result = import_rows(%w[FirstName LastName EMail CompletedOn], %w[Pat Example pat@example.org 3/14/2024])

        expect(registration_of(Person.find_by(email: "pat@example.org")).marked_attended_on).to eq(Date.new(2024, 3, 14))
        expect(result.rows.first.details).to include("Completed 3/14/2024")
      end

      it "reads an on-demand row's sign-up day when it has no CompletedOn" do
        event.update!(on_demand: true)

        import_rows(%w[FirstName LastName EMail RegisteredOn], %w[Pat Example pat@example.org 3/14/2024])

        expect(registration_of(Person.find_by(email: "pat@example.org")).marked_attended_on).to eq(Date.new(2024, 3, 14))
      end

      it "reads an existing on-demand registration's sign-up day when marking it attended" do
        event.update!(on_demand: true)
        person = create(:person, first_name: "Pat", last_name: "Example", email: "pat@example.org")
        registration = create(:event_registration, event: event, registrant: person, status: "registered")
        registration.update_columns(created_at: Time.find_zone(Event::PROGRAM_ZONE).local(2024, 5, 6, 10))

        import_rows(%w[FirstName LastName EMail], %w[Pat Example pat@example.org])

        expect(registration.reload).to have_attributes(status: "attended", marked_attended_on: Date.new(2024, 5, 6))
      end

      it "keeps the import day for a live row with no CompletedOn" do
        import_rows(%w[FirstName LastName EMail RegisteredOn], %w[Pat Example pat@example.org 3/14/2024])

        expect(registration_of(Person.find_by(email: "pat@example.org")).marked_attended_on).to eq(Event.program_today)
      end

      it "says when a CompletedOn isn't applied" do
        person = create(:person, first_name: "Sam", last_name: "Sample", email: "sam@example.org")
        create(:event_registration, event: event, registrant: person, status: "attended")

        result = import_rows(
          %w[FirstName LastName EMail Status CompletedOn],
          %w[Pat Example pat@example.org Registered 3/14/2024],
          %w[Sam Sample sam@example.org Attended 3/14/2024],
          %w[Lee Sample lee@example.org Attended soon]
        )

        expect(result.rows.map(&:warnings)).to eq([
          [ "Completed date “3/14/2024” not applied — the row isn't attended" ],
          [ "Completed date “3/14/2024” not applied — the registration keeps its own status" ],
          [ "Completed date “soon” not applied — not a date we can read" ]
        ])
        expect(registration_of(Person.find_by(email: "pat@example.org")).marked_attended_on).to be_nil
      end
    end

    describe "rows carrying a FileMaker code" do
      it "matches the person that code is already recorded on, with no name or email" do
        person = create(:person, first_name: "Pat", last_name: "Example", email: "pat@example.org",
                                 filemaker_code: "00006, 00009")

        result = import_rows(%w[FileMakerCode Status], %w[00009 Attended])

        expect(registration_of(person)).to be_present
        expect(result.rows.first.person_status).to eq(:matched_by_filemaker_code)
        expect(result.rows.first.last_name).to eq("Example")
      end

      it "falls back to email and name when the code matches nobody" do
        person = create(:person, first_name: "Pat", last_name: "Example", email: "pat@example.org")

        result = import_rows(%w[FileMakerCode FirstName LastName EMail],
                             [ "99999", "Pat", "Example", "pat@example.org" ])

        expect(registration_of(person)).to be_present
        expect(result.rows.first.person_status).to eq(:matched)
      end

      it "still needs a name when the code matches nobody" do
        result = import_rows(%w[FileMakerCode Status], %w[99999 Attended])

        expect(result.skipped.sole.skipped_reason).to eq("missing first name, last name")
      end
    end

    describe "rows without an email" do
      let!(:organization) { create(:organization, name: "Sunrise Center") }

      it "matches the same-named person affiliated with the row's organization" do
        create(:person, first_name: "Sam", last_name: "Sample")
        affiliated = create(:person, first_name: "Sam", last_name: "Sample")
        create(:affiliation, person: affiliated, organization: organization, title: "Counselor")

        result = import_rows(%w[FirstName LastName Organization], [ "Sam", "Sample", "Sunrise Center" ])

        expect(registration_of(affiliated)).to be_present
        expect(result.rows.first.person_status).to eq(:matched_by_name_and_organization)
      end

      it "matches by name alone when only one person carries it" do
        person = create(:person, first_name: "Sam", last_name: "Sample")

        expect { import_rows(%w[FirstName LastName], %w[Sam Sample]) }.not_to change(Person, :count)
        expect(registration_of(person)).to be_present
      end

      it "creates a new person with the next placeholder free for that name" do
        create(:person, first_name: "Sam", last_name: "Sample", email: "1@example.com")
        create(:person, first_name: "Sam", last_name: "Sample", email: "sam.sample@example.org")

        expect { import_rows(%w[FirstName LastName], %w[Sam Sample]) }.to change(Person, :count).by(1)

        expect(Person.where(first_name: "Sam", last_name: "Sample").pluck(:email)).to include("2@example.com")
      end

      it "leaves the first placeholder free for a different name to use" do
        create(:person, first_name: "Other", last_name: "Person", email: "1@example.com")

        import_rows(%w[FirstName LastName], %w[Sam Sample])

        expect(Person.find_by(first_name: "Sam", last_name: "Sample").email).to eq("1@example.com")
      end

      it "creates a new person when the name is ambiguous" do
        create_list(:person, 2, first_name: "Sam", last_name: "Sample")

        expect { import_rows(%w[FirstName LastName], %w[Sam Sample]) }.to change(Person, :count).by(1)
      end

      it "skips a repeat of the same name and organization in the file" do
        result = import_rows(%w[FirstName LastName Organization], [ "Sam", "Sample", "Sunrise Center" ], [ "Sam", "Sample", "Sunrise Center" ])

        expect(result.skipped.size).to eq(1)
      end
    end

    describe "organizations" do
      let!(:organization) { create(:organization, name: "Sunrise Center", website_url: "https://sunrise.example.org") }

      it "matches a name that differs only by punctuation or a legal suffix" do
        result = import_rows(%w[FirstName LastName EMail Organization], [ "Pat", "Example", "pat@example.org", "Sunrise Center, Inc." ])

        expect(registration_of(Person.find_by(email: "pat@example.org")).organizations).to eq([ organization ])
        expect(result.rows.first.organization_status).to eq(:linked_by_spelling)
      end

      it "adds the work address and position and takes the sheet's website" do
        import_rows(
          %w[FirstName LastName EMail Organization Position OrganizationWebsite OrganizationStreet OrganizationCity OrganizationState OrganizationZip],
          [ "Pat", "Example", "pat@example.org", "Sunrise Center", "Counselor", "https://other.example.org", "1 Main St", "Springfield", "IL", "62701" ]
        )
        person = Person.find_by(email: "pat@example.org")

        expect(organization.reload.website_url).to eq("https://other.example.org")
        expect(organization.addresses.pluck(:city)).to eq([ "Springfield" ])
        expect(person.affiliations.map(&:display_title)).to include("Counselor")
      end
    end

    describe "the person's profile" do
      let!(:sector) { create(:sector, :published, name: "Education") }
      let!(:age_group) { create(:category, :published, name: "Teens", category_type: create(:category_type, name: "AgeRange")) }

      let(:header) { %w[FirstName LastName EMail Street City State Zip Phone PrimarySector PrimaryAgeGroup Pronouns] }
      let(:row) { [ "Pat", "Example", "pat@example.org", "2 Oak Ave", "Springfield", "IL", "62701", "555-0100", "education", "Teens", "they/them" ] }

      it "fills a new person's address, phone, tags, and pronouns" do
        import_rows(header, row)
        person = Person.find_by(email: "pat@example.org")

        expect(person.addresses.find_by(primary: true).city).to eq("Springfield")
        expect(person.contact_methods.find_by(kind: :phone).value).to eq("555-0100")
        expect(person.primary_sector).to eq(sector)
        expect(person.primary_age_groups.map(&:id)).to eq([ age_group.id ])
        expect(person.pronouns).to eq("they/them")
      end

      it "saves an address the sheet gives no ZIP for" do
        import_rows(%w[FirstName LastName EMail Street City State], [ "Pat", "Example", "pat@example.org", "2 Oak Ave", "Springfield", "IL" ])

        expect(Person.find_by(email: "pat@example.org").addresses.sole).to have_attributes(street_address: "2 Oak Ave", zip_code: "")
      end

      it "saves an address the sheet gives no street for" do
        import_rows(%w[FirstName LastName EMail City State Zip], [ "Pat", "Example", "pat@example.org", "Springfield", "IL", "62701" ])

        expect(Person.find_by(email: "pat@example.org").addresses.sole).to have_attributes(street_address: "", zip_code: "62701")
      end

      it "stores the sheet's state, country, and address type as the dropdowns do" do
        import_rows(%w[FirstName LastName EMail Street City State Zip Country AddressType],
                    [ "Pat", "Example", "pat@example.org", "2 Oak Ave", "Fresno", "California", "93701", "USA", "Home" ])

        expect(Person.find_by(email: "pat@example.org").addresses.sole)
          .to have_attributes(state: "CA", country: "United States", address_type: "personal")
      end

      it "leaves a country it can't place blank and reports it with any unreadable state" do
        result = import_rows(%w[FirstName LastName EMail Street City State Zip Country],
                             [ "Pat", "Example", "pat@example.org", "1 Main St", "Kenmore", "Kenmore", "98028", "Narnia" ])

        expect(Person.find_by(email: "pat@example.org").addresses.sole.country).to be_nil
        expect(result.untranslated_addresses).to eq(country: { "Narnia" => 1 }, state: { "Kenmore" => 1 })
      end

      it "reads a missing country from the sheet's state" do
        import_rows(%w[FirstName LastName EMail Street City State Zip], [ "Pat", "Example", "pat@example.org", "1 King St", "Toronto", "ON", "M5H" ])

        expect(Person.find_by(email: "pat@example.org").addresses.sole).to have_attributes(state: "ON", country: "Canada")
      end

      it "names a new person by the sheet's nickname and keeps the first name as their legal first name" do
        import_rows(%w[FirstName Nickname LastName EMail], [ "Robert", "Bob", "Example", "bob@example.org" ])
        person = Person.find_by(email: "bob@example.org")

        expect([ person.first_name, person.legal_first_name ]).to eq(%w[Bob Robert])
      end

      it "matches a person stored under the sheet's nickname" do
        person = create(:person, first_name: "Bob", last_name: "Example", email: "bob@example.org")

        expect {
          import_rows(%w[FirstName Nickname LastName EMail], [ "Robert", "Bob", "Example", "bob@example.org" ])
        }.not_to change(Person, :count)
        expect(person.reload.legal_first_name).to eq("Robert")
      end

      it "makes the sheet's address a matched person's primary and takes its pronouns" do
        person = create(:person, first_name: "Pat", last_name: "Example", email: "pat@example.org", pronouns: "she/her")
        current = person.addresses.create!(street_address: "9 Elm St", city: "Portland", state: "OR", zip_code: "97201",
                                           locality: "Unknown", address_type: "personal", primary: true)

        import_rows(header, row)

        expect(current.reload).not_to be_primary
        expect(person.addresses.find_by(city: "Springfield")).to be_primary
        expect(person.reload.pronouns).to eq("they/them")
      end

      it "reports a person value it replaced" do
        person = create(:person, first_name: "Pat", last_name: "Example", email: "pat@example.org", pronouns: "she/her")

        result = import_rows(%w[FirstName LastName EMail Pronouns], [ "Pat", "Example", "pat@example.org", "they/them" ])

        expect(person.reload.pronouns).to eq("they/them")
        expect(result.rows.first.warnings).to include("Replaced pronouns “she/her” with “they/them”")
        expect(person.comments).to be_empty
      end

      it "stays quiet when the sheet agrees with what's on file" do
        person = create(:person, first_name: "Pat", last_name: "Example", email: "pat@example.org", pronouns: "they/them")

        result = import_rows(%w[FirstName LastName EMail Pronouns], [ "Pat", "Example", "pat@example.org", "they/them" ])

        expect(result.rows.first.warnings).to be_empty
        expect(person.comments).to be_empty
      end

      it "reports an organization value it replaced" do
        organization = create(:organization, name: "Sunrise Center", website_url: "https://sunrise.example.org")

        result = import_rows(%w[FirstName LastName EMail Organization OrganizationWebsite],
                             [ "Pat", "Example", "pat@example.org", "Sunrise Center", "https://other.example.org" ])

        expect(organization.reload.website_url).to eq("https://other.example.org")
        expect(result.rows.first.warnings)
          .to include("Replaced website “https://sunrise.example.org” with “https://other.example.org”")
        expect(organization.comments).to be_empty
      end

      it "reports a website that isn't a web address even when the organization has none" do
        organization = create(:organization, name: "Sunrise Center", website_url: nil)

        result = import_rows(%w[FirstName LastName EMail Organization OrganizationWebsite],
                             [ "Pat", "Example", "pat@example.org", "Sunrise Center", "Sunrise Center" ])

        expect(organization.reload.website_url).to be_nil
        expect(result.rows.first.warnings).to include("Skipped website — sheet said “Sunrise Center” (not a web address)")
        expect(organization.comments.sole.body).to eq(
          "Imported sheet disagreed and was not applied: Website “Sunrise Center” (not a web address)."
        )
      end

      it "warns about a sector it doesn't recognize" do
        result = import_rows(%w[FirstName LastName EMail AdditionalSectors], [ "Pat", "Example", "pat@example.org", "Education, Astronomy" ])

        expect(result.rows.first.warnings).to eq([ "Unknown sector “Astronomy”" ])
      end
    end

    describe "CE, scholarships, and follow-up flags" do
      let(:event) do
        create(:event, facilitator_training: true, start_date: 3.days.ago, end_date: 1.day.ago,
                       ce_hours_offered: 6, ce_hours_cost_cents: 2000)
      end

      it "enrolls the registrant in CE against their license" do
        import_rows(%w[FirstName LastName EMail CE LicenseType LicenseNumber], %w[Pat Example pat@example.org Yes LCSW 12345])
        ce = registration_of(Person.find_by(email: "pat@example.org")).continuing_education_registrations.sole

        expect(ce.professional_license).to have_attributes(kind: "LCSW", number: "12345")
      end

      it "applies the scholarship, then the payment across registration and CE, then comps the rest" do
        import_rows(%w[FirstName LastName EMail CE Scholarship ScholarshipGrant AmountPaid], %w[Pat Example pat@example.org Yes 3.00 Unfunded 10])
        registration = registration_of(Person.find_by(email: "pat@example.org"))
        ce = registration.continuing_education_registrations.sole

        expect(registration.scholarships.sole.amount_cents).to eq(300)
        expect(registration.allocations.find_by(source_type: "Payment").amount).to eq(799)
        expect(ce.allocations.find_by(source_type: "Payment").amount).to eq(201)
        expect(ce.allocations.find_by(source_type: "Discount").amount).to eq(1799)
        expect(registration).to be_paid_in_full
      end

      it "leaves a CE the row never mentions out of the payment and the comping discount" do
        person = create(:person, first_name: "Pat", last_name: "Example", email: "pat@example.org")
        registration = create(:event_registration, event: event, registrant: person, status: "registered")
        ce = ContinuingEducationRegistration.enroll!(event_registration: registration, number: "12345", kind: "LCSW")

        import_rows(%w[FirstName LastName EMail AmountPaid], [ "Pat", "Example", "pat@example.org", "7.50" ])

        expect(registration.reload).to be_paid_in_full
        expect(ce.reload.allocations).to be_empty
        expect(ce).not_to be_paid_in_full
      end

      describe "scholarship grants (ADR-0012 D9a)" do
        let(:header) { %w[FirstName LastName EMail Scholarship ScholarshipGrant] }
        let(:grant) { create(:grant, name: "Healing Fund", amount_cents: 1000) }
        let(:period) { grant.grant_periods.first }
        let(:pat) { [ "Pat", "Example", "pat@example.org", "5.00", "" ] }
        let(:sam) { [ "Sam", "Sample", "sam@example.org", "5.00", "" ] }

        def scholarship_of(email)
          registration_of(Person.find_by(email: email)).scholarships.sole
        end

        it "funds the scholarship from the grant picked for its row and leaves a past training's tasks open" do
          import_rows(header, pat, grants: { 1 => period })

          expect(scholarship_of("pat@example.org")).to have_attributes(grant: grant, amount_cents: 500, tasks_completed: false)
        end

        it "lets rows from one sheet go to different grants" do
          other = create(:grant, name: "Other Fund", amount_cents: 1000)
          import_rows(header, pat, sam, grants: { 1 => period, 2 => other.grant_periods.first })

          expect([ scholarship_of("pat@example.org").grant, scholarship_of("sam@example.org").grant ]).to eq([ grant, other ])
        end

        it "picks the grant a cell names exactly" do
          grant
          result = import_rows(header, [ *pat[0..3], "healing fund" ], dry_run: true)

          expect(result.rows.first).to have_attributes(scholarship_grant: period, scholarship_grant_picked: true)
        end

        it "asks for a pick when a cell names no grant" do
          result = import_rows(header, [ *pat[0..3], "Funder Z" ], dry_run: true)

          expect(result.rows.first).to be_scholarship_grant_needed
          expect(result.rows.first.warnings).to include("No grant is named “Funder Z” — pick one")
        end

        it "records an Unfunded scholarship with no grant" do
          import_rows(header, [ *pat[0..3], "Unfunded" ])

          expect(scholarship_of("pat@example.org").grant).to be_nil
        end

        it "stops on a scholarship with no grant picked, writing nothing" do
          preview = import_rows(header, pat, dry_run: true)

          expect(preview).not_to be_scholarships_fundable
          expect { import_rows(header, pat) }.to raise_error(described_class::ScholarshipFundingError)
          expect(Scholarship.count).to eq(0)
          expect(event.event_registrations.count).to eq(0)
        end

        it "stops on a grant the picks would draw past its room" do
          create(:scholarship, grant: grant, amount_cents: 600)
          preview = import_rows(header, pat, sam, dry_run: true, grants: { 1 => period, 2 => period })

          expect(preview.overdrawn_grants.sole).to have_attributes(grant_period: period, room_cents: 400, needed_cents: 1000)
          expect { import_rows(header, pat, sam, grants: { 1 => period, 2 => period }) }.to raise_error(described_class::ScholarshipFundingError)
          expect(grant.scholarships.count).to eq(1)
        end

        it "fits a grant with just enough room, counting none of this run's scholarships against it" do
          import_rows(header, pat, sam, grants: { 1 => period, 2 => period })

          expect(grant.scholarships.sum(:amount_cents)).to eq(1000)
        end

        it "says so when the registration already has a scholarship" do
          person = create(:person, first_name: "Pat", last_name: "Example", email: "pat@example.org")
          registration = create(:event_registration, event: event, registrant: person)
          create(:scholarship, recipient: person).tap { |award| award.create_allocation!(allocatable: registration, amount: 100) }
          result = import_rows(header, pat, dry_run: true, grants: { 1 => period })

          expect(result.scholarships_recorded).to eq(0)
          expect(result.rows.first.warnings).to include("Scholarship not applied — this registration already has one")
        end
      end

      it "reports nothing to pay when the scholarship already covers the cost" do
        result = import_rows(%w[FirstName LastName EMail Scholarship AmountPaid],
                             [ "Pat", "Example", "pat@example.org", "10.99", "10.99" ], dry_run: true)

        expect(result.rows.first.payment_status).to eq(:nothing_owed)
        expect(result.payments_recorded).to eq(0)
      end

      describe "a registration transferred out to another event" do
        let(:header) { %w[FirstName LastName EMail Scholarship ScholarshipGrant AmountPaid] }
        let(:person) { create(:person, first_name: "Pat", last_name: "Example", email: "pat@example.org") }
        let!(:registration) { create(:event_registration, event: event, registrant: person, status: "transferred_out") }
        let!(:destination) { create(:event_registration, registrant: person, transferred_from_registration: registration) }

        def pay_destination(cents)
          create(:allocation, allocatable: destination, amount: cents,
            source: create(:payment, amount_cents: cents, amount_cents_remaining: cents))
        end

        it "applies no money once the registration it moved to owes nothing, and says why" do
          pay_destination(event.cost_cents)
          row = [ "Pat", "Example", "pat@example.org", "5.00", "Unfunded", "5.00" ]

          preview = import_rows(header, row, dry_run: true)
          import_rows(header, row)

          expect(preview.rows.first.warnings).to include(
            "Scholarship not applied — the registration this one transferred to already covers the cost",
            "Payment not applied — the registration this one transferred to already covers the cost"
          )
          expect(preview.scholarships_recorded).to eq(0)
          expect(preview.payments_recorded).to eq(0)
          expect(registration.reload.allocations).to be_empty
          expect(Scholarship.count).to eq(0)
        end

        it "caps the scholarship at what the shared balance still owes" do
          pay_destination(event.cost_cents - 300)
          row = [ "Pat", "Example", "pat@example.org", "5.00", "Unfunded", "" ]

          preview = import_rows(header, row, dry_run: true)
          import_rows(header, row)

          expect(preview.rows.first.scholarship_cents).to eq(300)
          expect(preview.rows.first.warnings).to include(
            "Scholarship over $3 not applied — the registration this one transferred to covers the rest"
          )
          expect(registration.reload.scholarships.sole.amount_cents).to eq(300)
          expect(destination.reload).to be_paid_in_full
        end

        it "caps the payment at what the shared balance still owes" do
          pay_destination(event.cost_cents - 100)
          row = [ "Pat", "Example", "pat@example.org", "", "", "5.00" ]

          preview = import_rows(header, row, dry_run: true)
          import_rows(header, row)

          expect(preview.rows.first.warnings).to include(
            "Payment over $1 not applied — the registration this one transferred to covers the rest"
          )
          expect(registration.reload.allocations.sum(:amount)).to eq(100)
          expect(destination.reload).not_to be_over_allocated
        end
      end

      it "reads a count of CE hours as asking for CE" do
        import_rows(%w[FirstName LastName EMail CEHours], %w[Pat Example pat@example.org 6])

        expect(registration_of(Person.find_by(email: "pat@example.org")).continuing_education_registrations).to be_present
      end

      it "reads no CE from zero hours" do
        import_rows(%w[FirstName LastName EMail CEHours], %w[Pat Example pat@example.org 0])

        expect(registration_of(Person.find_by(email: "pat@example.org")).continuing_education_registrations).to be_empty
      end

      it "warns that CE stays unpaid when the row carries no payment" do
        result = import_rows(%w[FirstName LastName EMail CE], %w[Pat Example pat@example.org Yes], dry_run: true)

        expect(result.rows.first.warnings).to eq([ "CE stays unpaid ($20) — no CE certificate until it's paid" ])
      end

      it "sets the yes/no flags and completion dates" do
        import_rows(%w[FirstName LastName EMail InvoiceRequested PostSurveyCompleted], %w[Pat Example pat@example.org Yes Yes])
        registration = registration_of(Person.find_by(email: "pat@example.org"))

        expect(registration.invoice_requested).to be(true)
        expect(registration.post_survey_completed_at.in_time_zone(Event::PROGRAM_ZONE).to_date).to eq(event.ends_on)
      end

      it "stamps a dated completion at Pacific midnight" do
        import_rows(%w[FirstName LastName EMail CertificateSent], %w[Pat Example pat@example.org 3/14/2024])
        sent_at = registration_of(Person.find_by(email: "pat@example.org")).certificate_sent_at

        expect(sent_at).to eq(Date.new(2024, 3, 14).in_time_zone(Event::PROGRAM_ZONE))
      end
    end

    describe "one payment covering several people" do
      let(:event) { create(:event, facilitator_training: true, cost_cents: 50_000) }
      let(:header) { %w[FirstName LastName EMail AmountPaid PaymentType CheckNumber] }

      def registrations_for(*emails)
        emails.map { |email| registration_of(Person.find_by(email: email)) }
      end

      it "flags a check number that isn't digits and hyphens and records no payment" do
        result = import_rows(header, [ "Pat", "Example", "pat@example.org", "500.00", "Check", "Check #12345" ])

        expect(result.rows.first.payment_status).to eq(:invalid_check_number)
        expect(Payment.count).to eq(0)
      end

      it "splits one check repeated on every row across those registrations" do
        import_rows(header,
                    [ "Pat", "Example", "pat@example.org", "1000.00", "Check", "12345" ],
                    [ "Sam", "Sample", "sam@example.org", "1000.00", "Check", "12345" ])

        payments = Payment.where(amount_cents: 100_000)
        expect(payments.count).to eq(1)
        expect(registrations_for("pat@example.org", "sam@example.org")).to all(be_paid_in_full)
        expect(payments.sole.allocations.pluck(:amount)).to eq([ 50_000, 50_000 ])
        expect(Discount.count).to eq(0)
      end

      it "sums the rows when each carries that person's share" do
        import_rows(%w[FirstName LastName EMail AmountPaid PaymentType BulkPayment],
                    [ "Pat", "Example", "pat@example.org", "500.00", "Cash", "Team A" ],
                    [ "Sam", "Sample", "sam@example.org", "500.00", "Cash", "Team A" ])

        payment = Payment.sole
        expect(payment.amount_cents).to eq(100_000)
        expect(payment.allocations.pluck(:amount)).to eq([ 50_000, 50_000 ])
      end

      it "records the shared organization as the payer" do
        organization = create(:organization, name: "Sunrise Center")
        import_rows(%w[FirstName LastName EMail Organization AmountPaid PaymentType BulkPayment],
                    [ "Pat", "Example", "pat@example.org", "Sunrise Center", "1000.00", "Cash", "Team A" ],
                    [ "Sam", "Sample", "sam@example.org", "Sunrise Center", "1000.00", "Cash", "Team A" ])

        expect(Payment.sole).to have_attributes(organization: organization, person: nil)
      end

      it "adds no second payment when the same sheet is imported again" do
        rows = [ header,
                 [ "Pat", "Example", "pat@example.org", "1000.00", "Check", "12345" ],
                 [ "Sam", "Sample", "sam@example.org", "1000.00", "Check", "12345" ] ]

        2.times { import_rows(*rows) }

        expect(Payment.count).to eq(1)
        expect(Allocation.where(source_type: "Payment").count).to eq(2)
      end

      it "previews each person's share of the group rather than the whole payment" do
        result = import_rows(header,
                             [ "Pat", "Example", "pat@example.org", "1000.00", "Check", "12345" ],
                             [ "Sam", "Sample", "sam@example.org", "1000.00", "Check", "12345" ],
                             dry_run: true)

        expect(result.payments_recorded).to eq(1)
        expect(result.payments_amount_cents).to eq(100_000)
        expect(result.rows.map(&:payment_amount_cents)).to eq([ 50_000, 50_000 ])
        expect(result.rows.map(&:bulk_size)).to eq([ 2, 2 ])
        expect(result.rows.map(&:payment_total_cents)).to eq([ 100_000, 100_000 ])
      end

      it "shows up on the event's bulk payments page, reusing an existing bulk payment form" do
        form = create(:form, name: "Bulk payment", role: "bulk_payment")

        expect {
          import_rows(header,
                      [ "Pat", "Example", "pat@example.org", "1000.00", "Check", "12345" ],
                      [ "Sam", "Sample", "sam@example.org", "1000.00", "Check", "12345" ])
        }.not_to change(Form, :count)

        submission = event.form_submissions.find_by(role: "bulk_payment")
        expect(event.reload.bulk_payment_form).to eq(form)
        expect(submission.payment).to eq(Payment.sole)
        expect(submission.linked_registration_ids).to match_array(registrations_for("pat@example.org", "sam@example.org").map(&:id))
      end

      it "creates a bulk payment form only when the install has none" do
        expect {
          import_rows(header,
                      [ "Pat", "Example", "pat@example.org", "1000.00", "Check", "12345" ],
                      [ "Sam", "Sample", "sam@example.org", "1000.00", "Check", "12345" ])
        }.to change(Form, :count).by(1)

        expect(event.reload.bulk_payment_form.role).to eq("bulk_payment")
      end

      it "records the attendees so the card can match them to registrants" do
        form = create(:form, role: "bulk_payment")
        create(:form_field, form: form, field_identifier: "bulk_payment_attendees")

        import_rows(header,
                    [ "Pat", "Example", "pat@example.org", "1000.00", "Check", "12345" ],
                    [ "Sam", "Sample", "sam@example.org", "1000.00", "Check", "12345" ])

        attendees = event.form_submissions.find_by(role: "bulk_payment").bulk_payment_attendees
        expect(attendees.map { |a| a["last_name"] }).to eq(%w[Example Sample])
      end

      it "leaves a single-row payment off the bulk payments page" do
        create(:form, role: "bulk_payment")

        import_rows(header, [ "Pat", "Example", "pat@example.org", "500.00", "Check", "999" ])

        expect(event.form_submissions.where(role: "bulk_payment")).to be_empty
      end

      it "takes a row covering several people as a bulk payment, padding the unnamed attendees" do
        form = create(:form, role: "bulk_payment")
        create(:form_field, form: form, field_identifier: "bulk_payment_attendees")
        create(:form_field, form: form, field_identifier: "number_of_attendees")

        import_rows(%w[FirstName LastName EMail NoOfPersons AmountPaid PaymentType],
                    [ "Pat", "Example", "pat@example.org", "3", "1500.00", "Cash" ])

        submission = event.form_submissions.find_by(role: "bulk_payment")
        expect(submission.bulk_payment_attendee_count).to eq(3)
        expect(submission.bulk_payment_attendees.map { |a| a["last_name"] }).to eq(%w[Example TBD TBD])
      end

      it "leaves the unallocated balance on the payment for the people not yet added" do
        import_rows(%w[FirstName LastName EMail NoOfPersons AmountPaid PaymentType],
                    [ "Pat", "Example", "pat@example.org", "3", "1500.00", "Cash" ])
        registration = registration_of(Person.find_by(email: "pat@example.org"))

        expect(registration.allocations.find_by(source_type: "Payment").amount).to eq(50_000)
        expect(Payment.sole).to have_attributes(amount_cents: 150_000, amount_cents_remaining: 100_000)
        expect(registration.allocations.where(source_type: "Discount")).to be_empty
      end

      it "keeps an unrelated cash row on its own payment" do
        import_rows(%w[FirstName LastName EMail AmountPaid PaymentType],
                    [ "Pat", "Example", "pat@example.org", "500.00", "Cash" ],
                    [ "Sam", "Sample", "sam@example.org", "500.00", "Cash" ])

        expect(Payment.pluck(:amount_cents)).to eq([ 50_000, 50_000 ])
      end
    end

    it "lists the headers it doesn't recognize" do
      result = import_rows(%w[FirstName LastName EMail FavoriteColor], %w[Pat Example pat@example.org Blue], dry_run: true)

      expect(result.unrecognized_headers).to eq([ "FavoriteColor" ])
    end
  end

  def registration_for(email)
    event.event_registrations.find_by(registrant: Person.find_by(email: email))
  end
end
