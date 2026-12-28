# Shortens the exceptions in log lines, for BetterStack's monthly allowance:
# the three lines of backtrace nearest the error, for the exception and for each
# cause under it. They are the app's own lines, as Rails.backtrace_cleaner picks
# them, or, when it finds none, the first three of any kind.
#
# Each is a dup, because the logged exception is the same object that goes on up
# to Sentry, which should get the whole backtrace. It isn't a new exception
# built from the message, because some classes' initialize takes something else:
# ActiveJob::DeserializationError takes nothing, ActionView::Template::Error a
# template. The copy gets its own backtrace method, not set_backtrace, because
# ActionView::Template::Error reads its backtrace from the error it wraps.
shorten_exception = lambda do |exception|
  cause = exception.cause && shorten_exception.call(exception.cause)
  cleaner = Rails.backtrace_cleaner
  backtrace = exception.backtrace&.then do |lines|
    (cleaner.clean(lines).presence || cleaner.clean(lines, :all)).first(3)
  end

  exception.dup.tap do |copy|
    copy.define_singleton_method(:backtrace) { backtrace }
    copy.define_singleton_method(:cause) { cause }
  end
end

SemanticLogger.on_log do |log|
  next unless log.exception

  if [ ActionController::RoutingError, ActiveRecord::RecordNotFound ].any? { |k| log.exception.class <= k }
    # Mostly scanners. The message is enough.
    log.exception = log.exception.dup.tap do |copy|
      copy.define_singleton_method(:backtrace) { nil }
      copy.define_singleton_method(:cause) { nil }
    end
    next
  end

  log.exception = shorten_exception.call(log.exception)
end
