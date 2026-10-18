class CreatePlannedCapitals < ActiveRecord::Migration[8.1]
  def change
    create_table :planned_capitals do |t|
      t.references :game, null: false, foreign_key: true, index: false
      t.integer :number, null: false
      t.integer :x, null: false
      t.integer :y, null: false
      t.timestamps
      t.check_constraint "number > 0", name: "planned_capitals_number_positive"
    end
    add_index :planned_capitals, [ :game_id, :number ], unique: true
  end
end
