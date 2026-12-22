# Shortens the exceptions in log lines, for BetterStack's monthly allowance:
# the three lines of backtrace nearest the error, for the exception and for each
# cause under it. They are the app's own lines, or, when it has none, any that
# aren't from a gem.
#
# Each is a dup rather than a new exception built from the message, because
# some classes' initialize takes something else: ActiveJob::DeserializationError
# takes nothing, ActionView::Template::Error a template.
shorten_exception = lambda do |exception|
  cause = exception.cause && shorten_exception.call(exception.cause)
  outside_gems = exception.backtrace&.reject { |line| line.include?("/gems/") }
  app_lines = outside_gems&.select { |line| line.start_with?("#{Rails.root}/") }

  exception.dup.tap do |copy|
    copy.set_backtrace((app_lines.presence || outside_gems).first(3)) if outside_gems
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
