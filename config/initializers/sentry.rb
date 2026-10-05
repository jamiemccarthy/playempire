# What Sentry is allowed to collect, declared up front (sentry-ruby /
# sentry-rails 7.x).
#
# NEVER set `send_default_pii` here. On 7.x its writer is not a flag: it
# rebuilds the whole `data_collection` object, so assigning it after any
# `data_collection` line silently discards every one of them, and assigning it
# `true` turns on request bodies, the cookie jar, and SQL query data.
#
# The starting point is restrictive: cookies off, request bodies off, query
# params off, database query data off, headers on a deny list that always
# drops `Authorization` and `Cookie`, and `user_info` off. The lines below are
# what this app adds back, so deleting one makes Sentry collect less, never
# more. See the rails-stack skill, references/gems.md § sentry-rails.
Sentry.init do |config|
  config.dsn = ENV["SENTRY_DSN"]
  # Production only. SENTRY_DSN is in .env, and dotenv loads it in test as
  # well as development, so without this a local spec run that exercises an
  # error path reports to the same project the live site does.
  config.enabled_environments = %w[production]
  config.breadcrumbs_logger = [ :active_support_logger, :http_logger ]
  config.traces_sample_rate = 0.1
  config.environment = Rails.env

  # Added back: client IP and the signed-in user's identity — worth having
  # when debugging why one player's turn failed.
  config.data_collection.user_info = true

  # Added back: query strings, filtered by key. Values whose key matches
  # Sentry's built-in deny list (token, secret, key, password, and more) are
  # replaced with "[Filtered]" whatever the mode.
  config.data_collection.url_query_params = true

  # Left off, and stated so it is not loosened by accident: request bodies.
  # Sentry reads the body straight from Rack, so config.filter_parameters never
  # sees it; a collected sign-in body would carry the password field.
  config.data_collection.http_bodies = []

  # Sentry here is for exceptions and traces. On 7.x its Rails log subscribers
  # default to on and ship every SQL statement and controller action as a log
  # — including Solid Queue's and Solid Cable's constant polling. Logs go to
  # BetterStack instead.
  config.rails.structured_logging.enabled = false
end
