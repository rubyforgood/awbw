namespace :db do
  namespace :seed do
    # Each dev seed file is independent: it can be run on its own via its own
    # task, and looks up (rather than requires) data from the other dev seeds,
    # skipping gracefully when that data is absent. db:seed:dev runs them in
    # dependency order after the base db:seed so the full sample set is built.
    dev_seed_files = %w[
      organizations
      workshops
      quotes
      people_profiles
      story_share_content
      workshop_logs
      workshop_monthly_reports
      events_management
      event_index_states
      form_submission_changes
      resources
      faqs
      video_recordings
      notifications
      bookmarks
      analytics
      payments
      scholarships
      membership
      membership_reconciliation
      affiliation_history
      bulk_payments
      public_forms
      form_results_showcase
      annual_evaluation
      staff_aliases
      fm_archive
      address_duplicates
      organization_duplicates
      transfers
      report_history
    ]

    desc "Generate representative sample data for development"
    task dev: [ :environment, "db:seed", "db:seed:users" ] + dev_seed_files.map { |name| "db:seed:#{name}" }

    desc "Seed dev-only user variations (invite/lock/confirmation states)"
    task users: :environment do
      load Rails.root.join("db/seeds/dev/users.rb")
    end

    desc "Seed dev organizations"
    task organizations: :environment do
      load Rails.root.join("db/seeds/dev/organizations.rb")
    end

    desc "Seed dev workshops, categories/sectors, and variations"
    task workshops: :environment do
      load Rails.root.join("db/seeds/dev/workshops.rb")
    end

    desc "Seed dev quotes and workshop-quote links"
    task quotes: :environment do
      load Rails.root.join("db/seeds/dev/quotes.rb")
    end

    desc "Seed dev people profiles, affiliations, and addresses/sectors"
    task people_profiles: :environment do
      load Rails.root.join("db/seeds/dev/people_profiles.rb")
    end

    desc "Seed dev Story Share content (news, ideas, stories)"
    task story_share_content: :environment do
      load Rails.root.join("db/seeds/dev/story_share_content.rb")
    end

    desc "Seed dev workshop logs"
    task workshop_logs: :environment do
      load Rails.root.join("db/seeds/dev/workshop_logs.rb")
    end

    desc "Seed dev workshop monthly reports"
    task workshop_monthly_reports: :environment do
      load Rails.root.join("db/seeds/dev/workshop_monthly_reports.rb")
    end

    desc "Seed dev events, registrations, and form submissions"
    task events_management: :environment do
      load Rails.root.join("db/seeds/dev/events_management.rb")
    end

    desc "Seed one dev event per events-index card state"
    task event_index_states: :environment do
      load Rails.root.join("db/seeds/dev/event_index_states.rb")
    end

    desc "Seed dev resources"
    task resources: :environment do
      load Rails.root.join("db/seeds/dev/resources.rb")
    end

    desc "Seed a post-registration edit trail for a known person (dev only)"
    task form_submission_changes: :environment do
      load Rails.root.join("db/seeds/dev/form_submission_changes.rb")
    end

    desc "Seed dev FAQs"
    task faqs: :environment do
      load Rails.root.join("db/seeds/dev/faqs.rb")
    end

    desc "Seed dev video recordings"
    task video_recordings: :environment do
      load Rails.root.join("db/seeds/dev/video_recordings.rb")
    end

    desc "Seed dev notifications"
    task notifications: :environment do
      load Rails.root.join("db/seeds/dev/notifications.rb")
    end

    desc "Seed dev bookmarks for seed users"
    task bookmarks: :environment do
      load Rails.root.join("db/seeds/dev/bookmarks.rb")
    end

    desc "Seed dev analytics (Ahoy visits and events)"
    task analytics: :environment do
      load Rails.root.join("db/seeds/dev/analytics.rb")
    end

    desc "Seed sample payments, allocations, and refunds (dev only)"
    task payments: :environment do
      load Rails.root.join("db/seeds/dev/payments.rb")
    end

    desc "Seed sample scholarships and their allocations (dev only)"
    task scholarships: :environment do
      load Rails.root.join("db/seeds/dev/scholarships.rb")
    end

    desc "Seed memberships and invoices covering every status (dev only)"
    task membership: :environment do
      load Rails.root.join("db/seeds/dev/membership.rb")
    end

    desc "Seed membership payment reconciliation scenarios (dev only)"
    task membership_reconciliation: :environment do
      load Rails.root.join("db/seeds/dev/membership_reconciliation.rb")
    end

    desc "Seed 90 more memberships so every admin overview tab paginates (dev only)"
    task membership_pagination: :environment do
      load Rails.root.join("db/seeds/dev/membership_pagination.rb")
    end

    desc "Seed several years of trainings, memberships, comments and affiliation edits for one person (dev only)"
    task affiliation_history: :environment do
      load Rails.root.join("db/seeds/dev/affiliation_history.rb")
    end

    desc "Seed bulk payment demo submissions, payments, and allocations (dev only)"
    task bulk_payments: :environment do
      load Rails.root.join("db/seeds/dev/bulk_payments.rb")
    end

    desc "Seed standalone public forms with submissions and answers (dev only)"
    task public_forms: :environment do
      load Rails.root.join("db/seeds/dev/public_forms.rb")
    end

    desc "Seed a form covering every field type + varied answers for the results page (dev only)"
    task form_results_showcase: :environment do
      load Rails.root.join("db/seeds/dev/form_results_showcase.rb")
    end

    desc "Seed the Annual Evaluation form with sample submissions (dev only)"
    task annual_evaluation: :environment do
      load Rails.root.join("db/seeds/dev/annual_evaluation.rb")
    end

    desc "Seed invented FileMaker staff names and the portal users they mean (dev only)"
    task staff_aliases: :environment do
      load Rails.root.join("db/seeds/dev/staff_aliases.rb")
    end

    desc "Seed three fake FileMaker archive rows per table and link the first people/orgs to them (dev only)"
    task fm_archive: :environment do
      load Rails.root.join("db/seeds/dev/fm_archive.rb")
    end

    desc "Seed addresses that hit every address-dedupe matching rule, plus near-misses that stay separate"
    task address_duplicates: :environment do
      load Rails.root.join("db/seeds/dev/address_duplicates.rb")
    end

    desc "Seed organizations that hit every organization-dedupe name and FileMaker-code rule, plus near-misses"
    task organization_duplicates: :environment do
      load Rails.root.join("db/seeds/dev/organization_duplicates.rb")
    end

    desc "Seed transferred registrants covering paid, intends-to-pay, and partial balances"
    task transfers: :environment do
      load Rails.root.join("db/seeds/dev/transfers.rb")
    end

    desc "Seed last year's and this year's trainings and other events with mixed attendance for the reports hub"
    task report_history: :environment do
      load Rails.root.join("db/seeds/dev/report_history.rb")
    end

    # Dev runs jobs on the async adapter, and every job execution reloads app code
    # if a file changed since boot (an agent or editor touching the workspace while
    # setup runs). That unload happens on the job's thread mid-seed, so the seed
    # thread hits "uninitialized constant" errors. Seeding never wants a reload.
    task hold_code: :environment do
      Rails.application.reloader.check = -> { false }
    end

    ([ "users" ] + dev_seed_files).each { |name| task name => :hold_code }
  end

  task seed: "db:seed:hold_code"
end
