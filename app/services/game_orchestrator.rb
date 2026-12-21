# Creates a game from a set of options: the Game row now, and everything that
# talks to Docker later, in GameProvisionJob.
#
# Everything that must agree — the container's env, the econfig file, the
# schedule file, and the Game row — comes from one GameOptions object, so they
# cannot drift (D-19). The row is written here and the options travel to the
# job as its argument.
#
# Usage from the Rails console:
#
#   options = GameOptions.new(name: "beta", num_countries: 3)
#   GameOrchestrator.new(options).call
#   GameOrchestrator.new(options, created_by: user).call   # records who made it (D-85)
#
# It returns at once, with the game `pending` and not set up. The job creates
# and starts the container, waits for it to accept connections, and queues
# GameSetupJob. A request never waits on a container booting.
class GameOrchestrator
  class Error < StandardError; end

  attr_reader :game

  def initialize(options, created_by: nil)
    @options = options
    @created_by = created_by
  end

  def call
    raise Error, "game '#{options.name}' already exists" if Game.exists?(name: options.name)

    create_game_row
    GameProvisionJob.perform_later(@game, options.to_h)
    Rails.logger.info("[game-orchestrator] #{options.name}: created Game row (id=#{@game.id}); queued GameProvisionJob")
    @game
  end

  private

  attr_reader :options, :created_by

  # The exists? check in #call doesn't hold a lock, so a second admin
  # creating the same name at the same moment gets past it and loses here,
  # to the uniqueness validation or the unique index on games.name.
  def create_game_row
    @game = Game.create!(options.game_attributes.merge(created_by: created_by))
  rescue ActiveRecord::RecordNotUnique
    raise Error, "game '#{options.name}' already exists"
  rescue ActiveRecord::RecordInvalid => e
    raise Error, e.record.errors.of_kind?(:name, :taken) ? "game '#{options.name}' already exists" : e.message
  end
end
