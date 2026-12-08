require_relative "boot"

require "rails/all"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module Awbw
  class Application < Rails::Application
    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # config.time_zone = "Central Time (US & Canada)"
    # config.paths.add "app/extras", eager_load: true

    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    config.active_record.yaml_column_permitted_classes = [ Symbol, Date, Time, ActiveSupport::TimeWithZone, ActiveSupport::TimeZone ]

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks generators])
    config.paths.add "app/renderers", eager_load: true
    config.paths.add "app/decorators/concerns", eager_load: true
    config.paths.add "app/presenters", eager_load: true
    config.action_mailer.preview_paths = [
      Rails.root.join("test/mailers/previews"),
      Rails.root.join("spec/mailers/previews"),
      Rails.root.join("lib/mailer_previews")
    ]
    config.action_mailer.interceptors = %w[DeceasedRecipientFilter]

    config.generators do |g| # scaffold generator settings
      # g.orm :active_record             # Use ActiveRecord (default)
      # g.template_engine :erb           # Use ERB for templates
      g.test_framework :rspec, fixture: false  # Use RSpec, skip fixtures
      g.jbuilder false                 # Skip Jbuilder views
      g.helper false                   # Skip helper files
      g.assets false                   # Skip JS/CSS assets
      g.channel assets: false          # Skip ActionCable JS
    end
  end
end
