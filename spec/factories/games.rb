FactoryBot.define do
  factory :game do
    sequence(:name) { |n| "world-#{n}" }
    status { "running" }
  end
end
