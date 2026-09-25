FactoryBot.define do
  factory :forum_category do
    sequence(:name) { |n| "Category #{n}" }
  end

  factory :forum_thread do
    association :category, factory: :forum_category
    author { FactoryBot.create(:user) }
    sequence(:title) { |n| "Thread #{n}" }
  end

  factory :forum_post do
    association :thread, factory: :forum_thread
    author { FactoryBot.create(:user) }
    sequence(:body) { |n| "Post body #{n}" }
  end
end
