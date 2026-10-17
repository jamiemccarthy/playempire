require "rails_helper"

RSpec.describe SignupSession, type: :model do
  it "populates raw_token, token_digest, and expires_at on create" do
    ss = FactoryBot.create(:signup_session)

    expect(ss.raw_token).to be_present
    expect(ss.token_digest).to eq(SignupSession.digest(ss.raw_token))
    expect(ss.expires_at).to be_within(1.minute).of(SignupSession::EXPIRY.from_now)
  end

  it "does not persist the raw token" do
    ss = FactoryBot.create(:signup_session)
    reloaded = SignupSession.find(ss.id)

    expect(reloaded.raw_token).to be_nil
  end

  describe ".find_active_by_token" do
    it "returns the row for a valid token" do
      ss = FactoryBot.create(:signup_session)
      expect(SignupSession.find_active_by_token(ss.raw_token)).to eq(ss)
    end

    it "returns nil for an expired token" do
      ss = FactoryBot.create(:signup_session)
      ss.update_column(:expires_at, 1.minute.ago)

      expect(SignupSession.find_active_by_token(ss.raw_token)).to be_nil
    end

    it "returns nil for a consumed token" do
      ss = FactoryBot.create(:signup_session)
      ss.consume!

      expect(SignupSession.find_active_by_token(ss.raw_token)).to be_nil
    end

    it "returns nil for a blank token" do
      expect(SignupSession.find_active_by_token(nil)).to be_nil
      expect(SignupSession.find_active_by_token("")).to be_nil
    end
  end

  describe "#consume!" do
    it "sets consumed_at and drops out of the active scope" do
      ss = FactoryBot.create(:signup_session)
      expect { ss.consume! }.to change(ss, :consumed_at).from(nil)
      expect(SignupSession.active).not_to include(ss)
    end
  end

  it "sets password_digest via password= without validating length/confirmation" do
    ss = FactoryBot.create(:signup_session)
    ss.password = "passwordnjR5ywKTD9IX"

    expect(ss.password_digest).to be_present
    expect(ss).to be_valid
  end

  it "normalizes email_address" do
    ss = FactoryBot.create(:signup_session, email_address: " User@Example.com ")
    expect(ss.email_address).to eq("user@example.com")
  end
end
