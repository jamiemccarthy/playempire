# A message one country sent to others, stored in Rails now that the free-form
# communication commands are intercepted rather than forwarded to Empire (AD1,
# AD2). `kind` picks the audience: direct goes to named countries, announce to
# every country, wall to the sender's allies. Who actually received it is
# captured per-recipient in message_deliveries at send time, so a later change
# — a relation shift, a country joining — never rewrites an existing message.
class CreateMessages < ActiveRecord::Migration[8.1]
  def change
    create_table :messages do |t|
      t.references :game, null: false, foreign_key: true
      t.references :sender, null: false, foreign_key: { to_table: :countries }
      t.integer :kind, null: false, default: 0
      t.text :body, null: false
      t.timestamps
    end
  end
end
