# Serious-word hits become polymorphic (D-42): the recordable is an in-game
# Message or a forum post, so one word list and one admin queue serve both.
# A forum post is not in a game, so game_id becomes optional.
class MakeSeriousMatchesShared < ActiveRecord::Migration[8.1]
  # The recordable index is added concurrently, which PostgreSQL only allows
  # outside a transaction.
  disable_ddl_transaction!

  def up
    add_reference :serious_matches, :recordable, polymorphic: true, null: true,
                  index: { algorithm: :concurrently }
    safety_assured do
      execute <<~SQL
        UPDATE serious_matches
        SET recordable_type = 'Message', recordable_id = message_id
        WHERE message_id IS NOT NULL
      SQL
    end
    safety_assured do
      change_column_null :serious_matches, :game_id, true
      remove_column :serious_matches, :message_id
    end
  end

  def down
    add_reference :serious_matches, :message,
                  null: true, foreign_key: { to_table: :messages, on_delete: :nullify }
    execute <<~SQL
      UPDATE serious_matches
      SET message_id = recordable_id
      WHERE recordable_type = 'Message'
    SQL
    change_column_null :serious_matches, :game_id, false
    remove_reference :serious_matches, :recordable, polymorphic: true
  end
end
