FactoryBot.define do
  factory :game_reservation do
    game
    user
    sequence(:country_name) { |n| "Reserve#{n}" }
  end
end
