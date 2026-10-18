# Reads which countries one country is declared allied with, live from Empire,
# so that an "allies" message in Rails reaches exactly the set the server
# currently believes. Reading live is the point: a `declare` in Empire
# changes the next allied broadcast immediately, and a message's recipient set
# is captured at send time so a later relation change never rewrites history.
#
# Opened through a deity session, the only one whose `xdump relat` carries
# every country's actual attitudes unmasked (a mortal dump hides the ones it
# does not want to reveal). Mirrors WorldSnapshotCapture's open/read/close and
# error handling.
class RelationsRead
  def self.allies(game:, sender:)
    new(game: game, sender: sender).allies
  end

  def initialize(game:, sender:)
    @game = game
    @sender = sender
  end

  # The Countries in @game that @sender is allied with, or [] when the world
  # cannot be read (gateway down, or no relation record for the sender yet).
  def allies
    opened = false
    DeitySession.open(@game) do |session|
      opened = true
      records = EmpireGateway.relations(game: @game.name, session_id: session.fetch("id"))
      record = records.find { |r| r["uid"] == @sender.number }
      return [] if record.nil?

      numbers = record["relations"].each_index.select { |i| record["relations"][i] == "allied" } - [ @sender.number ]
      @game.countries.where(number: numbers)
    end
  rescue EmpireGateway::Error => error
    detail = opened ? "#{error.class}: #{error.message}" : "could not open deity session: #{error.message}"
    Rails.logger.error("[relations-read] #{@game.name}: #{detail}")
    []
  end
end
