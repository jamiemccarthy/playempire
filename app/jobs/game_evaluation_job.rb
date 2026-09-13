# Checks whether any running game's ending condition has been met, and finishes
# it if so. Runs periodically — the ending rules are evaluated on a schedule,
# not in a request path.
#
# See GameEnder for the rules themselves. This job iterates running games that
# have an ending_rule set, and calls GameEnder on each. A game with no
# ending_rule is skipped (admin_declared is always available as a manual
# action, even when no rule is set).
class GameEvaluationJob < ApplicationJob
  queue_as :default

  retry_on EmpireGateway::Unavailable, wait: 30.seconds, attempts: 3

  def perform
    Game.where(status: "running").where.not(ending_rule: nil).find_each do |game|
      GameEnder.new(game).call
    rescue => e
      Rails.logger.error("[game-evaluation] #{game.name}: #{e.class}: #{e.message}")
      Sentry.capture_exception(e) if defined?(Sentry)
    end
  end
end
