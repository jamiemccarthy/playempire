# An open play page makes these requests by itself, with nobody using it: the
# heartbeat every minute (SeenController) and the fetch each time its stream
# connects (TranscriptsController). Their "Completed" lines are logged only
# when the log level is debug, which production's RAILS_LOG_LEVEL=info isn't;
# each log line counts against the BetterStack allowance.
#
# Only a success (2xx) is left out. A redirect, a refusal, an error or an
# exception is logged as for any other controller, and so is anything the
# controller logs itself.
#
# rails_semantic_logger replaces Rails' Action Controller log subscriber with
# its own everywhere but development, so this patches that one.
require "rails_semantic_logger"

module RoutineRequestLogging
  CONTROLLERS_LOGGED_AT_DEBUG = %w[SeenController TranscriptsController].freeze

  def process_action(event)
    return if routine_success?(event.payload) && !controller_logger(event).debug?

    super
  end

  private

  def routine_success?(payload)
    CONTROLLERS_LOGGED_AT_DEBUG.include?(payload[:controller]) &&
      payload[:exception].nil? && payload[:status].to_i.between?(200, 299)
  end
end

RailsSemanticLogger::ActionController::LogSubscriber.prepend(RoutineRequestLogging)
