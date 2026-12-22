# Copies of the files on a game's config volume, which is on the VM and in no
# backup archive (D-89): one row per game, sharing its id, with a column named
# for each file. The volume is what the server reads; the copies are for
# rebuilding a game whose volume is gone (docs/restore-runbook.md).
#
# Write a game's config through `write`, so the two stay the same.
class GameConfig < ApplicationRecord
  FILES = %w[econfig ship_types schedule].freeze

  self.primary_key = "game_id"

  belongs_to :game

  # Writes `files`, a hash of names to contents, to the game's config volume,
  # then stores the copies.
  def self.write(game, files, manager: ContainerManager.new)
    manager.write_config(container_name(game), files)
    upsert({ game_id: game.id, **files.symbolize_keys }, unique_by: :game_id)
  end

  # Writes the stored copies back to the game's config volume, creating it if
  # it is gone. Returns their names.
  def self.restore(game, manager: ContainerManager.new)
    files = find_by(game_id: game.id)&.attributes.to_h.slice(*FILES).compact
    raise ArgumentError, "no econfig is stored for #{game.name}" unless files["econfig"]

    manager.write_config(container_name(game), files)
    files.keys
  end

  # Copies the files of each listed game with no econfig stored, which every
  # game's volume holds. A file the volume doesn't have stays null: a game
  # created before D-84 has no ship_types. `containers` is
  # ContainerManager#list. One game's failure doesn't stop the rest; the next
  # run tries it again.
  def self.copy_missing(containers, manager:)
    games = Game.where(container_name: containers.map { |container| container[:name] })
    games.where.not(id: where.not(econfig: nil).select(:game_id)).find_each do |game|
      files = FILES.to_h { |file| [ file.to_sym, manager.read_config(game.container_name, file) ] }
      # A copy already stored is newer than what was just read.
      keep_stored = FILES.map { |file| "#{file} = COALESCE(game_configs.#{file}, EXCLUDED.#{file})" }.join(", ")
      upsert({ game_id: game.id, **files }, unique_by: :game_id, on_duplicate: Arel.sql(keep_stored)) if files[:econfig]
    rescue ContainerManager::Error => e
      Rails.logger.warn("[game-config] #{game.name}: #{e.message}")
    end
  end

  def self.container_name(game) = game.container_name || ContainerManager.container_name(game.id)
  private_class_method :container_name
end
