require "active_support/core_ext/integer/time"

Rails.application.configure do
  # Settings specified here will take precedence over those in config/application.rb.

  # Code is not reloaded between requests.
  config.enable_reloading = false

  # Eager load code on boot for better performance and memory savings (ignored by Rake tasks).
  config.eager_load = true

  # Full error reports are disabled.
  config.consider_all_requests_local = false

  # Turn on fragment caching in view templates.
  config.action_controller.perform_caching = true

  # Cache assets for far-future expiry since they are all digest stamped.
  config.public_file_server.headers = { "cache-control" => "public, max-age=#{1.year.to_i}" }

  # Enable serving of images, stylesheets, and JavaScripts from an asset server.
  # config.asset_host = "http://assets.example.com"

  # Uploads go to the production R2 bucket. Container-local disk would lose
  # every file on each deploy.
  config.active_storage.service = :cloudflare
  # Browsers fetch files straight from R2 instead of through Rails. Read by
  # helpers via Rails.application.config.active_storage.asset_host — there is
  # no ActiveStorage.asset_host module reader, don't reach for one.
  config.active_storage.asset_host = "https://assets.playempire.net"

  # Cloudflare terminates TLS and forwards plain HTTP to kamal-proxy, then
  # Thruster. Without assume_ssl, Rails sees HTTP and force_ssl redirects
  # forever.
  config.assume_ssl = true
  config.force_ssl  = true

  # Kamal's health check reaches /up over plain HTTP with no Host header, so
  # it has to be exempt from the redirect or every deploy is marked unhealthy.
  config.ssl_options = { redirect: { exclude: ->(request) { request.path == "/up" } } }

  # No log_tags / config.logger here — rails_semantic_logger owns the log
  # stream (see config/application.rb). Setting them again doubles it.

  # Change to "debug" to log everything (including potentially personally-identifiable information!).
  config.log_level = ENV.fetch("RAILS_LOG_LEVEL", "info")

  # Prevent health checks from clogging up the logs.
  # Matched with ===, so a Regexp covers /up and /up/jobs.
  config.silence_healthcheck_path = %r{\A/up(/jobs)?\z}

  # Don't log any deprecations.
  config.active_support.report_deprecations = false

  # Replace the default in-process memory cache store with a durable alternative.
  config.cache_store = :solid_cache_store

  # Replace the default in-process and non-durable queuing backend for Active Job.
  config.active_job.queue_adapter = :solid_queue
  # connects_to is set in config/application.rb, which pins Solid Queue to the
  # primary database. It cannot live here — environment files load later and
  # would win.

  # Surface delivery failures rather than dropping them silently.
  config.action_mailer.raise_delivery_errors = true

  # Host used by links generated in mailer templates.
  config.action_mailer.default_url_options = { host: "playempire.net" }

  # Brevo over plain SMTP — no provider gem involved. The login is the
  # auto-assigned <numeric-id>@smtp-brevo.com address, not the signup email.
  # The key is restricted to the VM's IP, so sends from anywhere else are
  # rejected; development delivers to letter_opener and never reaches Brevo.
  #
  # Mail must be sent From an address at mail.playempire.net — that subdomain
  # is what carries the DKIM records Brevo signs with, and the apex has no
  # authentication of its own. See ApplicationMailer's default from:.
  #
  # enable_starttls: :always refuses to log in to a server that doesn't offer
  # TLS, so the key is never sent in plain text.
  config.action_mailer.delivery_method = :smtp
  config.action_mailer.smtp_settings = {
    address:              "smtp-relay.brevo.com",
    port:                 587,
    authentication:       :login,
    enable_starttls:      :always,
    user_name:            ENV["BREVO_SMTP_LOGIN"],
    password:             ENV["BREVO_SMTP_KEY"]
  }

  # Enable locale fallbacks for I18n (makes lookups for any locale fall back to
  # the I18n.default_locale when a translation cannot be found).
  config.i18n.fallbacks = true

  # Do not dump schema after migrations.
  config.active_record.dump_schema_after_migration = false

  # Only use :id for inspections in production.
  config.active_record.attributes_for_inspect = [ :id ]

  # reCAPTCHA v3 is only verified when this is true — see RecaptchaVerifier.
  # Off in dev/test so neither environment needs real reCAPTCHA credentials.
  config.x.enable_recaptcha = true

  # Every game here must record its Empire server's container name in
  # empire_host. See config.x.empire_default_host in config/application.rb.
  config.x.empire_default_host = nil

  # DNS rebinding and Host-header protection.
  config.hosts = [
    "playempire.net",
    /.*\.playempire\.net/,  # www., assets., etc.
    # The gateway posts to /internal/... over the private Docker network,
    # addressing this role by the network alias config/deploy.yml gives it.
    # That Host header is not playempire.net, so without this line every post
    # comes back "Blocked hosts".
    "playempire-internal"
  ]

  # /up arrives with no Host header, so it has to be exempt here too.
  config.host_authorization = { exclude: ->(request) { request.path == "/up" } }
end
