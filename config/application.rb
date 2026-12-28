require_relative "boot"

require "rails/all"
require_relative "../app/middleware/cloudflare_real_ip"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

# By hand, because the logger is built before Rails can autoload it.
require_relative "../lib/short_exception_formatter"

module Playempire
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks])

    # Rewrite the client IP from Cloudflare's CF-Connecting-IP header before
    # ActionDispatch::RemoteIp reads it. rack-attack throttles on
    # request.remote_ip, which without this is a Cloudflare edge address for
    # every request — so one visitor's burst would rate-limit everyone.
    # Safe to trust unconditionally because the Hetzner firewall only accepts
    # 443 from Cloudflare's ranges (`bin/check-origin-firewall` checks that).
    config.middleware.insert_before ActionDispatch::RemoteIp, CloudflareRealIp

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

    # Backs EmailAddress#address (see app/models/email_address.rb). Same
    # reasoning as connects_to above: ActiveRecord::Railtie's own
    # "active_record_encryption.configuration" initializer reads
    # config.active_record.encryption and calls ActiveRecord::Encryption.configure
    # before config/initializers/*.rb ever loads, so setting these keys from an
    # initializer is too late — it silently configures with nil keys instead.
    # Keys come from ENV, matching this project's convention for every other
    # secret, rather than Rails encrypted credentials.
    config.active_record.encryption.primary_key         = ENV["ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY"]
    config.active_record.encryption.deterministic_key   = ENV["ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY"]
    config.active_record.encryption.key_derivation_salt = ENV["ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT"]

    # Where the gateway connects for a game whose empire_host column is empty.
    # Locally that is an Empire server on this machine. Production sets it to
    # nil, because there 127.0.0.1 is the gateway's own container: a game with
    # no host recorded must fail with a reason rather than dial loopback.
    config.x.empire_default_host = "127.0.0.1"

    config.semantic_logger.application = "playempire"
    config.semantic_logger.environment = Rails.env
    config.rails_semantic_logger.appenders do |appenders|
      if Rails.env.local?
        # Only created while serving requests, so rspec and rake stay quiet.
        appenders.add_server(io: $stdout, formatter: :color)
      else
        # Created in every context, so Solid Queue jobs and rake tasks reach
        # Vector and BetterStack too.
        appenders.add(io: $stdout, formatter: ShortExceptionFormatter.new)
      end
    end
  end
end
