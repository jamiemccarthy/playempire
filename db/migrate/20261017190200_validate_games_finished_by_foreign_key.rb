class ValidateGamesFinishedByForeignKey < ActiveRecord::Migration[8.1]
  def change
    validate_foreign_key :games, :users, column: :finished_by_id
  end
end
