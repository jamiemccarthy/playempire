# Runs `starvation` (free: it costs no BTUs) on one player's own session after
# an update and keeps what Empire printed on the country row, with the turn it
# was read on, for the warnings pane (R-100). Enqueued once per playing country
# by GameStatusRefresher when the turn advances. Never opens a deity session,
# and never runs `budget`, which costs a BTU (D-58).
class StarvationReadJob < ApplicationJob
  queue_as :default

  # Reads closer together than this are skipped, so a burst of turn changes
  # costs the country's session one read.
  MIN_INTERVAL = 30.seconds

  def perform(country)
    return unless country.user_id && country.game.running?
    return if country.starvation_read_at && country.starvation_read_at > MIN_INTERVAL.ago
    # NOFOOD is fixed for a game's life, so once Empire has said it, every
    # later read would say the same.
    return unless country.starvation_can_happen?

    game = country.game
    session = EmpireGateway.open_session(
      game: game.name, country: country.gateway_name, password: country.empire_password
    )
    batch = EmpireGateway.run_command(game: game.name, session_id: session.fetch("id"), line: "starvation")
    text = (batch["lines"] || []).map { |line| (line["runs"] || []).map { |run| run["text"] }.join }.join("\n")

    country.update!(starvation_output: text, starvation_turn: game.reload.turn, starvation_read_at: Time.current)
    EmpireOutputBroadcast.warnings(game: game.name, country: country.gateway_name)
  rescue EmpireGateway::Error => e
    # The player may be mid-question, or the gateway restarting; the pane keeps
    # the earlier output, which is labelled with its own turn.
    Rails.logger.warn("[starvation-read] #{country.game.name}/#{country.name}: #{e.class}: #{e.message}")
  end
end
