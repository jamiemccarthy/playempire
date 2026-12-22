# Copies of the files on each game's config volume, so a game can be rebuilt
# without it. A row shares its game's id, and is apart from games because
# nearly every request loads a games row and none needs these.
class CreateGameConfigs < ActiveRecord::Migration[8.1]
  def change
    create_table :game_configs, primary_key: :game_id, id: :bigint, default: nil do |t|
      t.foreign_key :games
      t.text :econfig
      t.text :ship_types
      t.text :schedule
      t.timestamps
    end
  end
end
