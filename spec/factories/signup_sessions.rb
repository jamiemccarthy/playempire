FactoryBot.define do
  factory :signup_session do
    sequence(:email_address) { |n| "signup#{n}@example.com" }
  end
end
