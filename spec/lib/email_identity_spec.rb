require "rails_helper"

RSpec.describe EmailIdentity do
  describe ".canonicalize" do
    it "strips and downcases" do
      expect(EmailIdentity.canonicalize(" User@Example.com ")).to eq("user@example.com")
    end
  end

  describe ".hmac" do
    it "is stable for the same canonicalized address" do
      expect(EmailIdentity.hmac("user@example.com")).to eq(EmailIdentity.hmac(" User@Example.com "))
    end

    it "differs for different addresses" do
      expect(EmailIdentity.hmac("a@example.com")).not_to eq(EmailIdentity.hmac("b@example.com"))
    end
  end
end
