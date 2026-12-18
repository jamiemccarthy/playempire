require "rails_helper"

RSpec.describe PurgeExpiredSignupSessionsJob do
  it "deletes expired sign-up sessions and leaves active ones" do
    expired = FactoryBot.create(:signup_session)
    expired.update_column(:expires_at, 1.minute.ago)
    active = FactoryBot.create(:signup_session)

    described_class.perform_now

    expect(SignupSession.all).to contain_exactly(active)
  end
end
