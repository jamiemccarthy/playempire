# Moderation state for the messages between countries (D-41).
#
# `blocks` records that one user does not want to hear from another, one pair
# per row and permanent across games — a block is about the two people, not
# the game. Because a block is mutual (your mail does not reach them and theirs
# does not reach you), a delivery checks either direction. `mute_notifications`
# on users turns off a message's *live* arrival (the transcript line and the
# unread-count tick on an open play page) while still letting it land in the
# inbox for later.
class AddMessageModeration < ActiveRecord::Migration[8.1]
  def change
    create_table :blocks do |t|
      # No standalone blocker_id index: the unique pair index below leads with
      # it. blocked_id gets its own, because the reverse lookup (who blocked
      # me) is the hot query.
      t.references :blocker, null: false, foreign_key: { to_table: :users }, index: false
      t.references :blocked, null: false, foreign_key: { to_table: :users }, index: false
      t.timestamps

      t.index [ :blocker_id, :blocked_id ], unique: true
      t.index [ :blocked_id ]
    end

    add_column :users, :mute_notifications, :boolean, null: false, default: false
  end
end
