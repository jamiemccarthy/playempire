# A command a player ran, recorded by the gateway as history. One row per
# command, keyed by (game, country, sequence) so a country's commands read back
# in order and a duplicated gateway post cannot write twice.
#
# `command` is the command line with any password redacted (the gateway applies
# `Interceptions.redact` before it is sent). `output` is the batch of lines that
# command produced, gzipped JSON. `turn` is the game turn at ingest, stamped
# from the Game row; it is derived, not part of the identity key. `kind` is 0
# for a command forwarded to Empire, 1 for one the gateway intercepted and
# answered itself (country, players, info, help, change).
class CreateCommands < ActiveRecord::Migration[8.1]
  def change
    create_table :commands do |t|
      # No single-column game_id index: the composite indexes below all lead
      # with game_id, so a bare game_id lookup is served by them.
      t.references :game, null: false, foreign_key: true, index: false
      t.references :country, null: false, foreign_key: true
      t.integer :sequence, null: false
      t.datetime :issued_at, null: false
      t.integer :turn, null: true
      t.integer :kind, null: false, default: 0
      t.text :command, null: false
      t.binary :output, null: false
      t.timestamps

      t.index [ :game_id, :country_id, :sequence ], unique: true
      t.index [ :game_id, :turn ]
      t.index [ :game_id, :country_id, :issued_at ]
    end
  end
end
