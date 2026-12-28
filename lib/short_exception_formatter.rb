# Writes a log line as JSON with its exception shortened, for BetterStack's
# monthly allowance: the three lines of backtrace nearest the error, for the
# exception and for each cause under it. They are the app's own lines, as
# Rails.backtrace_cleaner picks them, or, when it finds none, the first three of
# any kind.
#
# It trims the hash about to be printed and never changes the exception, which
# goes on up to Sentry with its whole backtrace.
class ShortExceptionFormatter < SemanticLogger::Formatters::Json
  MAX_LINES = 3

  def exception
    return unless log.exception

    super
    entry = hash[:exception]

    # Mostly scanners. The message is enough.
    return hash[:exception] = entry.slice(:name, :message) if not_found?

    while entry
      entry[:stack_trace] = nearest_lines(entry[:stack_trace])
      entry = entry[:cause]
    end
  end

  private
    def not_found?
      case log.exception
      when ActionController::RoutingError, ActiveRecord::RecordNotFound then true
      else false
      end
    end

    def nearest_lines(lines)
      return unless lines

      cleaner = Rails.backtrace_cleaner
      (cleaner.clean(lines).presence || cleaner.clean(lines, :all)).first(MAX_LINES)
    end
end
