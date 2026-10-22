FactoryBot.define do
  factory :user do
    # Random strings, so no email/password pair is in a breach list: Chrome
    # checks the part before the @ together with the password, and a flagged
    # pair swallows a system spec's input (see spec/support/capybara.rb).
    sequence(:email_address) { |n| "userajqvxmcroxvu#{n}@example.com" }
    password { "passwordnjR5ywKTD9IX" }
    sequence(:display_name) { |n| "Player #{n}" }

    trait :admin do
      admin { true }
    end
  end
end
