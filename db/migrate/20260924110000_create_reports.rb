# A player flagging a message for the game's moderators (AD6).
#
# The whole point is durability independent of the message's fate: `body` and
# `sender_name` are snapshotted here at report time, so the report still reads
# as it did even if the underlying message is later edited or removed. The
# `message` reference therefore nullifies on delete rather than cascading —
# the report outlives the message; it is one of the few things in the app
# that may hold a reference to a gone message. The admin queue (AD10) works
# from these rows.
class CreateReports < ActiveRecord::Migration[8.1]
  def change
    create_table :reports do |t|
      t.references :game, null: false, foreign_key: true
      t.references :message, null: true, foreign_key: { on_delete: :nullify }
      t.references :reporter, null: false, foreign_key: { to_table: :users }
      t.text :body, null: false
      t.string :sender_name, null: false
      t.timestamps
    end
  end
end
