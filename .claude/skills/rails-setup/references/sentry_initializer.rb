# Removes the request body, cookies, and Authorization header from every event
# before it is sent.
#
# `send_default_pii` below is on, because it is what attaches the client IP and
# the signed-in user's identity — the two things that make an error report
# actionable. It also attaches two things that must not leave the server:
#
#   - The request body. Sentry's RequestInterface reads it straight off Rack, so
#     `config.filter_parameters` never sees it (sentry-rails applies that filter
#     only in its log subscribers). Without this hook, a failed sign-in posts the
#     plaintext password to Sentry.
#   - The full cookie jar, including the session cookie, which is replayable by
#     anyone with access to the Sentry dashboard.
#
# Header names arrive already normalized to `Cookie` / `Authorization` — Sentry
# strips the `HTTP_` prefix and capitalizes each segment.
#
# The `rescue` is deliberate: an exception raised inside `before_send` makes
# Sentry drop the event, which would turn a bug in this hook into missing error
# reports.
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
  config.breadcrumbs_logger = [ :active_support_logger, :http_logger ]
  config.traces_sample_rate = 0.1
  config.environment = Rails.env
  config.send_default_pii = true

  # Both hooks are needed: traces_sample_rate above means transaction events are
  # sampled too, and they carry the same request data.
  config.before_send = SENTRY_SCRUB_REQUEST
  config.before_send_transaction = SENTRY_SCRUB_REQUEST
end
