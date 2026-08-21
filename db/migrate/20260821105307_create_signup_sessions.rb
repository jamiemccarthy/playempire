class CreateSignupSessions < ActiveRecord::Migration[8.1]
  def change
    create_table :signup_sessions do |t|
      t.string   :email_address,   null: false
      t.string   :token_digest,    null: false
      t.string   :password_digest                # set at signup step 3, then copied to User
      t.datetime :expires_at,      null: false
      t.datetime :consumed_at                    # set when User is created
      t.string   :ip_address
      t.timestamps
    end
    add_index :signup_sessions, :token_digest, unique: true
    add_index :signup_sessions, :email_address
  end
end
