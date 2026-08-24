# One row per country: the "telnet in a browser" transcript, captured so the
# play page can restore it on reload instead of starting blank. See
# Scrollback and ScrollbackCapture.
class CreateScrollbacks < ActiveRecord::Migration[8.1]
  def change
    create_table :scrollbacks do |t|
      t.references :country, null: false, foreign_key: true, index: { unique: true }
      t.text :recent, null: false, default: ""
      t.binary :archive

      t.timestamps
    end
  end
end
