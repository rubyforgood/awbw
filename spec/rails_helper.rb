ENV['RAILS_ENV'] = 'test'

require File.expand_path('../config/environment', __dir__)
# Prevent database truncation if the environment is production
abort("The Rails environment is running in production mode!") if Rails.env.production?

require 'shoulda/matchers'
require 'spec_helper'
require 'rspec/rails'
require 'factory_bot_rails'
require "action_policy/rspec"

# Add additional requires below this line. Rails is not loaded until this point!

# Setup Shoulda Matchers
Shoulda::Matchers.configure do |config|
  config.integrate do |with|
    with.test_framework :rspec
    with.library :rails
  end
end

# Requires supporting ruby files with custom matchers and macros, etc, in
# spec/support/ and its subdirectories. Files matching `spec/**/*_spec.rb` are
# run as spec files by default. This means that files in spec/support that end
# in _spec.rb will both be required and run as specs, causing the specs to be
# run twice. It is recommended that you do not name files matching this glob to
# end with _spec.rb. You can configure this pattern with the --pattern
# option on the command line or in ~/.rspec, .rspec or `.rspec-local`.
#
# The following line is provided for convenience purposes. It has the downside
# of increasing the boot-up time by auto-requiring all files in the support
# directory. Alternatively, in the individual `*_spec.rb` files, manually
# require only the support files necessary.
Dir[Rails.root.join('spec', 'support', '**', '*.rb')].sort.each { |f| require f }

# Checks for pending migrations and applies them before tests are run.
# If you are not using ActiveRecord, you can remove these lines.
abort("bin/setup is rebuilding this workspace's databases. Rerun the specs once it finishes.") if SetupLock.held?

begin
  ActiveRecord::Migration.maintain_test_schema!
rescue ActiveRecord::PendingMigrationError => e
  puts e.to_s.strip
  exit 1
end

ActiveJob::Base.queue_adapter = :test

RSpec.configure do |config|
  # Gives travel method for time helpers
  config.include ActiveSupport::Testing::TimeHelpers
  # RSpec doesn't run minitest teardown, so travel_to never auto-reverts — freeze
  # one example and the frozen clock leaks into later specs. Always reset after
  # each example (no-op when time wasn't traveled).
  config.after { travel_back }

  # ActiveSupport::CurrentAttributes (Current.user/source) is only auto-reset by
  # the executor around real requests/jobs. Controller/view/service specs set it
  # in the test thread with no executor to clear it, so a stale Current leaks
  # into later examples and silently changes model behavior that branches on it
  # (Organization affiliation-lock validation, AhoyTrackable lifecycle tracking).
  # Reset after every example, like travel_back above (no-op when nothing set it).
  config.after { Current.reset }

  # Include pagination helper globally
  config.include PaginationHelpers
  config.include LegacyReconciliationHelpers

  # Remove this line if you're not using ActiveRecord or ActiveRecord fixtures
  config.fixture_paths = [ "#{::Rails.root}/spec/fixtures" ]

  # If you're not using ActiveRecord, or you'd prefer not to run each of your
  # examples within a transaction, remove the following line or assign false
  # instead of true.
  config.use_transactional_fixtures = true
  config.include Devise::Test::IntegrationHelpers, type: :request
  config.include Devise::Test::IntegrationHelpers, type: :system
  config.include Devise::Test::ControllerHelpers, type: :view
  config.include Devise::Test::ControllerHelpers, type: :controller

  config.include AssetUploadHelpers, type: :system

  # You can uncomment this line to turn off ActiveRecord support entirely.
  # config.use_active_record = false

  # RSpec Rails can automatically mix in different behaviours to your tests
  # based on their file location, for example enabling you to call `get` and
  # `post` in specs under `spec/controllers`.
  #
  # You can disable this behaviour by removing the line below, and instead
  # explicitly tag your specs with their type, e.g.:
  #
  #     RSpec.describe UsersController, type: :controller do
  #       # ...
  #     end
  #
  # The different available types are documented in the features, such as in
  # https://relishapp.com/rspec/rspec-rails/docs
  config.infer_spec_type_from_file_location!

  # Filter lines from Rails gems in backtraces.
  config.filter_rails_from_backtrace!
  # arbitrary gems may also be filtered via:
  # config.filter_gems_from_backtrace("gem name")

  # ensure that warden is configured for running in test mode.

  config.before(:suite) { Warden.test_mode! }
  config.after { Warden.test_reset! }

  config.include ActiveJob::TestHelper

  # ==> Mailer Prevention (add this block)
  config.before(:each) do
    ActionMailer::Base.delivery_method = :test
    ActionMailer::Base.deliveries.clear
  end
  # <== End Mailer Prevention

  # Clear jobs
  config.before(:each) do
    clear_enqueued_jobs
    clear_performed_jobs
  end

  config.include ActiveStorageValidations::Matchers
end
