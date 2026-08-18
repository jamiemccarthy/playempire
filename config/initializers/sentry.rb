# Strips the request body, cookies, and Authorization header from an event.
#
# send_default_pii below is on, which is what attaches client IP and user
# identity — worth having when debugging why one player's turn failed. It also
# attaches the request body and the full cookie jar, and those need to go:
#
#   - RequestInterface reads the body straight from Rack, so
#     config.filter_parameters never sees it. sentry-rails applies that filter
#     only in its log subscribers. Without this hook, a failed sign-in posts
#     the plaintext password to Sentry.
#   - The session cookie would otherwise appear on every error event, and is
#     replayable by anyone with access to the dashboard.
#
# Rescues itself: an exception raised here would drop the event, turning a
# reporting bug into silence.
SENTRY_SCRUB_REQUEST = lambda do |event, _hint|
  request = event.request if event.respond_to?(:request)

  if request
    request.cookies = nil
    request.data = nil
    request.headers&.delete("Cookie")
    request.headers&.delete("Authorization")
  end

  event
rescue StandardError
  event
end

Sentry.init do |config|
  config.dsn = ENV["SENTRY_DSN"]
  # Production only. SENTRY_DSN is in .env, and dotenv loads it in test as
  # well as development, so without this a local spec run that exercises an
  # error path reports to the same project the live site does.
  config.enabled_environments = %w[production]
  config.breadcrumbs_logger = [ :active_support_logger, :http_logger ]
  config.traces_sample_rate = 0.1
  config.environment = Rails.env
  config.send_default_pii = true

  config.before_send = SENTRY_SCRUB_REQUEST
  config.before_send_transaction = SENTRY_SCRUB_REQUEST
end
