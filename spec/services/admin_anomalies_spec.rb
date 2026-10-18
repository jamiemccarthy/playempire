require "rails_helper"

# R-82
RSpec.describe AdminAnomalies, type: :service do
  it "names a game whose deity lock expired without being released" do
    stuck = FactoryBot.create(:game, name: "stuck", deity_locked_until: 2.minutes.ago, deity_lock_token: "t")

    findings = AdminAnomalies.all

    expect(findings.map(&:game)).to eq([ stuck ])
    expect(findings.first.message).to include("never released")
  end

  it "says nothing of a lock that is free or still held" do
    FactoryBot.create(:game, name: "free", deity_locked_until: nil)
    FactoryBot.create(:game, name: "busy", deity_locked_until: 2.minutes.from_now, deity_lock_token: "t")

    expect(AdminAnomalies.all).to be_empty
  end
end
