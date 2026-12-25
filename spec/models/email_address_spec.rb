require "rails_helper"

RSpec.describe EmailAddress, type: :model do
  describe ".for" do
    it "creates exactly one row per canonicalized address" do
      expect { EmailAddress.for("user@example.com") }.to change(EmailAddress, :count).by(1)
    end

    it "returns the same row for a second call with different case/whitespace" do
      first  = EmailAddress.for("user@example.com")
      second = EmailAddress.for(" User@Example.com ")

      expect(second).to eq(first)
      expect(EmailAddress.count).to eq(1)
    end
  end

  # `create_or_find_by!` is the step `for` takes after finding no row, so calling
  # it with one there is what happens when another request adds the row between.
  it "finds the row another request created first" do
    existing = EmailAddress.for("user@example.com")

    expect(EmailAddress.create_or_find_by!(hmac: existing.hmac) { |ea| ea.address = "user@example.com" }).to eq(existing)
  end

  describe ".lookup" do
    it "finds an existing row without creating one" do
      created = EmailAddress.for("user@example.com")

      expect { expect(EmailAddress.lookup("user@example.com")).to eq(created) }
        .not_to change(EmailAddress, :count)
    end

    it "returns nil for an unknown address and creates no row" do
      expect { expect(EmailAddress.lookup("nobody@example.com")).to be_nil }
        .not_to change(EmailAddress, :count)
    end
  end

  it "encrypts the address at rest" do
    ea = EmailAddress.for("user@example.com")

    raw = ActiveRecord::Base.connection.select_value(
      "SELECT address FROM email_addresses WHERE id = #{ea.id}"
    )

    expect(raw).not_to include("user@example.com")
    expect(ea.reload.address).to eq("user@example.com")
  end

  describe "#verify!" do
    it "sets verified_at" do
      ea = FactoryBot.create(:email_address)
      expect { ea.verify! }.to change(ea, :verified?).from(false).to(true)
    end

    it "is idempotent" do
      ea = FactoryBot.create(:email_address)
      ea.verify!
      first_verified_at = ea.verified_at

      ea.verify!

      expect(ea.verified_at).to eq(first_verified_at)
    end
  end

  describe "#disable! / #reenable!" do
    it "sets and clears disabled_at and disabled_reason" do
      ea = FactoryBot.create(:email_address)

      ea.disable!(reason: "bounced")
      expect(ea.disabled?).to be true
      expect(ea.disabled_reason).to eq("bounced")

      ea.reenable!
      expect(ea.disabled?).to be false
      expect(ea.disabled_reason).to be_nil
    end

    it "disable! is idempotent" do
      ea = FactoryBot.create(:email_address)
      ea.disable!(reason: "bounced")
      first_disabled_at = ea.disabled_at

      ea.disable!(reason: "different reason")

      expect(ea.disabled_at).to eq(first_disabled_at)
      expect(ea.disabled_reason).to eq("bounced")
    end
  end
end
