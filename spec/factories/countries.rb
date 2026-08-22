FactoryBot.define do
  factory :country do
    game
    user
    sequence(:number) { |n| (n % 99) + 1 }
    # Empire stores the name in char[20] and looks countries up by it, so keep
    # factory names short and distinct.
    sequence(:name) { |n| "Freedonia#{n}" }
  end
end
