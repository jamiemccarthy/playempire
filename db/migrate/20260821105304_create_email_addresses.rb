class CreateEmailAddresses < ActiveRecord::Migration[8.1]
  def change
    create_table :email_addresses do |t|
      t.string   :hmac,            null: false   # HMAC-SHA256 lookup key, keyed by EMAIL_HMAC_KEY
      t.text     :address,         null: false   # Rails `encrypts :address` — ciphertext at rest
      t.datetime :verified_at
      t.datetime :disabled_at
      t.string   :disabled_reason
      t.timestamps
    end
    add_index :email_addresses, :hmac, unique: true
  end
end
