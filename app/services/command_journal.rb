# Persists one command journal record sent by the gateway. Called from the
# internal output controller when a batch carries a `journal` block — the
# gateway's record of the command that produced that batch.
#
# The gateway is the source of truth for identity: `sequence` comes from it, so
# a command retried onto the same (game, country, sequence) key and a duplicate
# post is a no-op rather than a double write. `turn` is stamped here from the
# Game row, which GameStatusRefresher keeps current from `xdump game` — the
# gateway cannot know the turn, because Empire's prompt carries only minutes and
# BTUs.
class CommandJournal
  def self.record(game:, country:, sequence:, issued_at:, command:, output:, intercepted: false)
    return nil if sequence.nil? || command.blank?
    raise ArgumentError, "output must be plain JSON data, not #{output.class}" unless json_data?(output)

    game = resolve_game(game)
    country = resolve_country(country, game)
    return nil if game.nil? || country.nil?

    existing = Command.find_by(game: game, country: country, sequence: sequence)
    return existing if existing

    command_row = Command.create!(
      game: game,
      country: country,
      sequence: sequence,
      issued_at: Time.zone.parse(issued_at.to_s),
      turn: game.turn,
      kind: intercepted ? :intercepted : :command,
      command: command,
      output: Command.gzip(JSON.generate(output))
    )
    # Typing `budget` is what fills the warnings pane's budget section (R-100).
    EmpireOutputBroadcast.warnings(game: game.name, country: country.gateway_name) if Command.budget?(command)
    # Each typed command may tick a step of the first-session checklist (R-104).
    EmpireOutputBroadcast.checklist(game: game.name, country: country.gateway_name) unless FirstSessionChecklist.new(country).dismissed?
    command_row
  rescue ActiveRecord::RecordNotUnique
    # Two gateway posts racing on the same key: the loser re-finds the row the
    # winner wrote.
    Command.find_by(game: game, country: country, sequence: sequence)
  end

  # Only hashes, arrays, strings, numbers, booleans and nil, which JSON
  # round-trips. Anything else (ActionController::Parameters, say) would be
  # stored as its Ruby inspect text.
  def self.json_data?(value)
    case value
    when Hash then value.all? { |key, each| (key.is_a?(String) || key.is_a?(Symbol)) && json_data?(each) }
    when Array then value.all? { |each| json_data?(each) }
    else [ String, Integer, Float, true, false, nil ].any? { |type| type === value }
    end
  end
  private_class_method :json_data?

  def self.resolve_game(game)
    return game if game.is_a?(Game)
    return nil if game.blank?

    Game.find_by(name: game)
  end
  private_class_method :resolve_game

  def self.resolve_country(country, game)
    return country if country.is_a?(Country)
    return nil if game.nil? || country.blank?

    game.countries.find_by(name: country)
  end
  private_class_method :resolve_country
end
