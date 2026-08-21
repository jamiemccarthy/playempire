class CreateUsers < ActiveRecord::Migration[8.1]
  def change
    create_table :users do |t|
      t.references :email_address, null: false, foreign_key: true, index: { unique: true }
      t.string     :password_digest, null: false
      t.datetime   :last_password_reset_sent_at
      t.datetime   :last_login_at

      t.timestamps
    end
  end
end
