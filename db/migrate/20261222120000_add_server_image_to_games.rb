# The image a game's container was created from. GameReconciliationJob fills it
# in, for existing games too.
class AddServerImageToGames < ActiveRecord::Migration[8.1]
  def change
    add_column :games, :server_image, :string
  end
end
