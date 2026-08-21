require "rails_helper"

RSpec.describe PasswordReset, type: :model do
  it "populates raw_token, token_digest, and expires_at on create" do
    reset = FactoryBot.create(:password_reset)

    expect(reset.raw_token).to be_present
    expect(reset.token_digest).to eq(PasswordReset.digest(reset.raw_token))
    expect(reset.expires_at).to be_within(1.minute).of(PasswordReset::EXPIRY.from_now)
  end

  describe ".find_active_by_token" do
    it "returns the row for a valid token" do
      reset = FactoryBot.create(:password_reset)
      expect(PasswordReset.find_active_by_token(reset.raw_token)).to eq(reset)
    end

    it "returns nil for an expired token" do
      reset = FactoryBot.create(:password_reset)
      reset.update_column(:expires_at, 1.minute.ago)

      expect(PasswordReset.find_active_by_token(reset.raw_token)).to be_nil
    end

    it "returns nil for a consumed token" do
      reset = FactoryBot.create(:password_reset)
      reset.consume!

      expect(PasswordReset.find_active_by_token(reset.raw_token)).to be_nil
    end
  end

  describe "#consume!" do
    it "sets consumed_at and drops out of the active scope" do
      reset = FactoryBot.create(:password_reset)
      expect { reset.consume! }.to change(reset, :consumed_at).from(nil)
      expect(PasswordReset.active).not_to include(reset)
    end
  end
end
