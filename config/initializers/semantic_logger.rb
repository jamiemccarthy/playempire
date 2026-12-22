# Shortens the exceptions in log lines, for BetterStack's monthly allowance:
# at most three lines of backtrace, none of them from a gem, for the exception
# and for each cause under it.
#
# Each is a dup rather than a new exception built from the message, because
# some classes' initialize takes something else: ActiveJob::DeserializationError
# takes nothing, ActionView::Template::Error a template.
shorten_exception = lambda do |exception|
  cause = exception.cause && shorten_exception.call(exception.cause)
  app_lines = exception.backtrace&.reject { |line| line.include?("/gems/") }

  exception.dup.tap do |copy|
    copy.set_backtrace(app_lines.last(3)) if app_lines
    copy.define_singleton_method(:cause) { cause }
  end
end

SemanticLogger.on_log do |log|
  next unless log.exception

  if [ ActionController::RoutingError, ActiveRecord::RecordNotFound ].any? { |k| log.exception.class <= k }
    log.exception = log.exception.class.new(log.exception.message)
    next
  end

  log.exception = shorten_exception.call(log.exception)
end
