# Reports become polymorphic (D-42): the reportable is an in-game Message or a
# forum post, so one report class and one admin queue serve both. A forum post
# is not in a game, so game_id becomes optional.
class MakeReportsShared < ActiveRecord::Migration[8.1]
  # The reportable index is added concurrently, which PostgreSQL only allows
  # outside a transaction.
  disable_ddl_transaction!

  def up
    add_reference :reports, :reportable, polymorphic: true, null: true,
                  index: { algorithm: :concurrently }
    safety_assured do
      execute <<~SQL
        UPDATE reports
        SET reportable_type = 'Message', reportable_id = message_id
        WHERE message_id IS NOT NULL
      SQL
    end
    safety_assured do
      change_column_null :reports, :game_id, true
      remove_column :reports, :message_id
    end
  end

  def down
    add_reference :reports, :message,
                  null: true, foreign_key: { to_table: :messages, on_delete: :nullify }
    execute <<~SQL
      UPDATE reports
      SET message_id = reportable_id
      WHERE reportable_type = 'Message'
    SQL
    change_column_null :reports, :game_id, false
    remove_reference :reports, :reportable, polymorphic: true
  end
end
