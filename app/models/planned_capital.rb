# Where fairland placed one country's capital when it built the game's world
# (D-22). Read from the world's newcap_script when the game is created, since
# the script is the only record of it; set up game creates a country at each.
class PlannedCapital < ApplicationRecord
  belongs_to :game

  validates :number, numericality: { only_integer: true, greater_than: 0 }, uniqueness: { scope: :game_id }
  validates :x, :y, numericality: { only_integer: true }
end
