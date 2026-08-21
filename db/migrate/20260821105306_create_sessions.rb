class CreateSessions < ActiveRecord::Migration[8.1]
  def change
    create_table :sessions do |t|
      # index: false — the composite index below on [:user_id, :last_used_at]
      # already covers plain user_id lookups (leftmost-column rule), so a
      # separate single-column index would be redundant.
      t.references :user, null: false, foreign_key: true, index: false
      t.string     :ip_address
      t.string     :user_agent, limit: 1024
      t.datetime   :last_used_at

      t.timestamps
    end
    add_index :sessions, [ :user_id, :last_used_at ]
  end
end
