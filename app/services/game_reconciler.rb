# Compares the containers Docker has against the games in the database, and
# reports drift.
#
# Every game container carries the label `empire.game_id` with the game's
# database id. The reconciler enumerates those containers and compares:
#
#   * A container with no matching Game row is orphaned — the game was
#     destroyed but the container was not.
#   * A Game row with no matching container is missing — the container
#     crashed or was removed manually.
#   * A container whose status does not match the game's status is
#     inconsistent — e.g., a stopped container for a running game.
#
# The reconciler does not fix drift; it reports it. The caller decides what
# to do, because stopping or destroying a container is a human act when a
# game is running.
class GameReconciler
  Drift = Struct.new(:kind, :game_id, :game_name, :container_id, :container_status, :detail, keyword_init: true)

  attr_reader :drift

  # `container_lister` is any object that responds to `#list`, returning an
  # array of hashes with `:id`, `:labels` (a hash), `:status` (a string like
  # "running" or "exited"). In production this is the ContainerManager; in
  # tests it is a stub.
  def initialize(container_lister:)
    @container_lister = container_lister
    @drift = []
  end

  def call
    @drift = []
    containers = list_game_containers
    # Only containers the app created carry the label; a game on a Kamal
    # accessory has no container_name and nothing labeled to compare with.
    games = Game.where.not(container_name: nil).index_by(&:id)

    # Containers with no matching game row.
    containers.each do |container|
      game_id = container[:labels]["empire.game_id"]&.to_i
      game = games.delete(game_id)

      if game.nil?
        @drift << Drift.new(
          kind: :orphaned_container,
          container_id: container[:id],
          container_status: container[:status],
          detail: "Container #{container[:id]} is labeled for game ##{game_id} but no game row exists"
        )
      elsif status_mismatch?(game, container)
        @drift << Drift.new(
          kind: :status_mismatch,
          game_id: game.id,
          game_name: game.name,
          container_id: container[:id],
          container_status: container[:status],
          detail: "Game #{game.name} is #{game.status} but its container is #{container[:status]}"
        )
      end
    end

    # Game rows with no matching container.
    games.each_value do |game|
      @drift << Drift.new(
        kind: :missing_container,
        game_id: game.id,
        game_name: game.name,
        detail: "Game #{game.name} expects a container but none was found"
      )
    end

    @drift
  end

  def any_drift?
    @drift.any?
  end

  private

  def list_game_containers
    @container_lister.list.select do |container|
      container[:labels]&.key?("empire.game_id")
    end
  end

  # A running or pending game should have a running container. A finished
  # or stopped game should have an exited container (or no container at all,
  # which is handled by the missing-container check above).
  def status_mismatch?(game, container)
    if game.running? || game.status == "pending"
      container[:status] != "running"
    elsif game.finished? || game.status == "stopped"
      container[:status] == "running"
    else
      false
    end
  end
end
