# Be sure to restart your server when you modify this file.

# ActionController::LogSubscriber#start_processing always logs "Processing
# by .../Parameters:" at :info, via ActionController::Base.logger (a single
# logger shared by every controller — there's no per-controller override
# point, and ActionController::Base.log_at can't reach it either, since it's
# implemented as an around_action and this fires before any callback runs).
#
# Internal::* controllers are hit by the gateway process rather than browsed
# by a player, so their request/params logging is downgraded to :debug here —
# same treatment as ActiveRecord's per-query SQL logging, and hidden by the
# same RAILS_LOG_LEVEL=info.
require "action_controller/log_subscriber"

module InternalControllerQuietProcessingLog
  def start_processing(event)
    return super unless event.payload[:controller].to_s.start_with?("Internal::")
    return unless logger.debug?

    payload = event.payload
    params = payload[:params].except(*ActionController::LogSubscriber::INTERNAL_PARAMS)
    format = payload[:format]
    format = format.to_s.upcase if format.is_a?(Symbol)
    format = "*/*" if format.nil?

    debug "Processing by #{payload[:controller]}##{payload[:action]} as #{format}"
    debug "  Parameters: #{params.inspect}" unless params.empty?
  end
end

ActionController::LogSubscriber.prepend(InternalControllerQuietProcessingLog)
