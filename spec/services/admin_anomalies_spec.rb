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

  describe "turns that have stopped" do
    def running(**attrs) = FactoryBot.create(:game, status: "running", **attrs)

    it "names a running game whose next update is overdue past the grace period" do
      late = running(name: "late", next_update_at: (AdminAnomalies::UPDATE_GRACE + 1.minute).ago)

      expect(AdminAnomalies.all.map(&:game)).to eq([ late ])
      expect(AdminAnomalies.all.first.message).to include("hasn't happened")
    end

    it "names a running game with no update for several intervals" do
      stalled = running(name: "stalled", update_minutes: 10, next_update_at: 5.minutes.from_now,
                        last_update_at: (10 * AdminAnomalies::STALLED_INTERVALS + 1).minutes.ago)

      expect(AdminAnomalies.all.map(&:game)).to eq([ stalled ])
      expect(AdminAnomalies.all.first.message).to include("every 10 minutes")
    end

    it "says nothing of a game on time, within the grace period, or not running" do
      running(name: "ontime", update_minutes: 10, next_update_at: 5.minutes.from_now, last_update_at: 5.minutes.ago)
      running(name: "grace", next_update_at: (AdminAnomalies::UPDATE_GRACE - 1.minute).ago)
      FactoryBot.create(:game, name: "done", status: "finished", finished_at: 1.day.ago, next_update_at: 1.day.ago)

      expect(AdminAnomalies.all).to be_empty
    end
  end
end
