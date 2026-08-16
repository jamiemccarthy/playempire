SemanticLogger.on_log do |log|
  next unless log.exception

  if [ ActionController::RoutingError, ActiveRecord::RecordNotFound ].any? { |k| log.exception.class <= k }
    log.exception = log.exception.class.new(log.exception.message)
    next
  end

  if log.exception.backtrace
    app_lines = log.exception.backtrace.reject { |line| line.include?("/gems/") }
    replacement = log.exception.class.new(log.exception.message)
    replacement.set_backtrace(app_lines.last(3))
    log.exception = replacement
  end
end
