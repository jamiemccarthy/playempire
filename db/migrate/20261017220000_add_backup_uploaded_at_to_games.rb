class AddBackupUploadedAtToGames < ActiveRecord::Migration[8.1]
  def change
    add_column :games, :backup_uploaded_at, :datetime
  end
end
