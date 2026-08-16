require_relative "boot"

require "rails/all"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module Playempire
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # config.time_zone = "Central Time (US & Canada)"
    # config.eager_load_paths << Rails.root.join("extras")

    # Solid Queue and Solid Cache share the primary database. This must live
    # in application.rb — environment files load later and the gem defaults
    # would win there.
    config.solid_queue.connects_to = { database: { writing: :primary, reading: :primary } }
    config.solid_cache.connects_to = { database: { writing: :primary, reading: :primary } }

    config.semantic_logger.application = "playempire"
    config.semantic_logger.environment = Rails.env
    config.rails_semantic_logger.appenders do |appenders|
      if Rails.env.local?
        # Only created while serving requests, so rspec and rake stay quiet.
        appenders.add_server(io: $stdout, formatter: :color)
      else
        # Created in every context, so Solid Queue jobs and rake tasks reach
        # Vector and BetterStack too.
        appenders.add(io: $stdout, formatter: :json)
      end
    end
  end
end
