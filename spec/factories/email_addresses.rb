FactoryBot.define do
  factory :email_address do
    sequence(:address) { |n| "address#{n}@example.com" }

    # Route through EmailAddress.for so hmac/address stay consistent with how
    # the app creates rows — a hand-built hmac would drift from EmailIdentity.
    initialize_with { EmailAddress.for(address) }
  end
end
