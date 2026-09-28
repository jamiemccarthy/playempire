# One copy of a message addressed to one country, carrying its own read state.
# The recipient list a message was sent to is frozen here at send time; unread
# counts and the inbox are queries over these rows.
class CreateMessageDeliveries < ActiveRecord::Migration[8.1]
  def change
    create_table :message_deliveries do |t|
      # No single-column message_id or recipient_id indexes: the composite
      # indexes below all lead with one or the other, so the bare lookups they
      # would serve are covered by them.
      t.references :message, null: false, foreign_key: true, index: false
      t.references :recipient, null: false, foreign_key: { to_table: :countries }, index: false
      t.datetime :read_at, null: true
      t.timestamps

      t.index [ :message_id, :recipient_id ], unique: true
      t.index [ :recipient_id, :read_at ]
      t.index [ :recipient_id, :created_at ]
    end
  end
end
