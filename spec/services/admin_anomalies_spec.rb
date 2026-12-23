require "rails_helper"

# R-82
RSpec.describe AdminAnomalies, type: :service do
  let(:container_manager) { instance_double(ContainerManager, availability: :available, list: []) }

  before do
    allow(ContainerManager).to receive(:new).and_return(container_manager)
    allow(EmpireGateway).to receive(:up?).and_return(true)
  end

  describe "services the site depends on" do
    it "reports the game-containers service unreachable, with no game" do
      allow(container_manager).to receive(:availability).and_return(:service_unreachable)

      expect(AdminAnomalies.all)
        .to contain_exactly(have_attributes(game: nil, message: /\Athe game-containers service is unreachable, so no game can be created/))
    end

    it "reports Docker not answering the game-containers service, with no game" do
      allow(container_manager).to receive(:availability).and_return(:docker_unreachable)

      expect(AdminAnomalies.all)
        .to contain_exactly(have_attributes(game: nil, message: /\Athe game-containers service can't reach Docker/))
    end

    it "reports the gateway unreachable, with no game" do
      allow(EmpireGateway).to receive(:up?).and_return(false)

      expect(AdminAnomalies.all).to contain_exactly(have_attributes(game: nil, message: /gateway is unreachable/))
    end
  end

  describe "game rows and containers that don't match" do
    def container(game_id, status) = { id: "c#{game_id}", name: "playempire-game-#{game_id}", labels: { "empire.game_id" => game_id.to_s }, status: status }

    it "names a game whose container is gone, and one whose container's state doesn't match its own" do
      gone = FactoryBot.create(:game, name: "gone", status: "running", container_name: "playempire-game-1")
      halted = FactoryBot.create(:game, name: "halted", status: "running", container_name: "playempire-game-2")
      allow(container_manager).to receive(:list).and_return([ container(halted.id, "exited") ])

      expect(AdminAnomalies.all).to contain_exactly(
        have_attributes(game: gone, message: "its container is gone"),
        have_attributes(game: halted, message: "is running but its container is exited")
      )
    end

    it "reports a container left over from a game that no longer exists, with no game" do
      allow(container_manager).to receive(:list).and_return([ container(999_999, "running") ])

      expect(AdminAnomalies.all)
        .to contain_exactly(have_attributes(game: nil, message: /left over from a game that no longer exists/))
    end

    it "says nothing of a game whose container matches it" do
      game = FactoryBot.create(:game, name: "fine", status: "running", container_name: "playempire-game-3")
      allow(container_manager).to receive(:list).and_return([ container(game.id, "running") ])

      expect(AdminAnomalies.all).to be_empty
    end

    it "doesn't list containers when the service is unreachable, which is its own finding" do
      allow(container_manager).to receive(:availability).and_return(:service_unreachable)

      expect(AdminAnomalies.all).to contain_exactly(have_attributes(message: /service is unreachable/))
      expect(container_manager).not_to have_received(:list)
    end

    it "says so when the containers can't be listed" do
      allow(container_manager).to receive(:list).and_raise(ContainerManager::Error, "game-containers unreachable: Net::ReadTimeout")

      expect(AdminAnomalies.all)
        .to contain_exactly(have_attributes(game: nil, message: /\Agame containers couldn't be listed: game-containers unreachable/))
    end
  end

  describe "game containers Docker restarted after a crash" do
    def container(game, restart_count:, restarting: false, started_at: 10.minutes.ago, status: "running")
      { id: "c#{game.id}", name: game.container_name, labels: { "empire.game_id" => game.id.to_s }, status: status,
        restart_count: restart_count, restarting: restarting, started_at: started_at.utc.iso8601 }
    end

    let(:game) { FactoryBot.create(:game, name: "crashy", status: "running", container_name: "playempire-game-41") }

    it "names a game whose container Docker is restarting over and over" do
      allow(container_manager).to receive(:list)
        .and_return([ container(game, restart_count: 6, restarting: true, status: "restarting") ])

      expect(AdminAnomalies.all).to include(
        have_attributes(game: game, message: "its container keeps crashing: Docker has restarted it 6 times and is waiting to try again")
      )
    end

    it "names a game whose container Docker restarted within RESTART_WINDOW" do
      started = 20.minutes.ago.change(usec: 0)
      allow(container_manager).to receive(:list).and_return([ container(game, restart_count: 1, started_at: started) ])

      expect(AdminAnomalies.all).to contain_exactly(
        have_attributes(game: game, message: "its container crashed and Docker restarted it, 1 time in all, most recently at #{started.utc.iso8601}")
      )
    end

    it "says nothing of a restart longer ago than RESTART_WINDOW, or of a container never restarted" do
      other = FactoryBot.create(:game, name: "steady", status: "running", container_name: "playempire-game-42")
      allow(container_manager).to receive(:list).and_return([
        container(game, restart_count: 2, started_at: AdminAnomalies::RESTART_WINDOW.ago - 1.minute),
        container(other, restart_count: 0)
      ])

      expect(AdminAnomalies.all).to be_empty
    end

    it "lists the containers once for both container checks" do
      allow(container_manager).to receive(:list).and_return([ container(game, restart_count: 0) ])

      AdminAnomalies.all

      expect(container_manager).to have_received(:list).once
    end
  end

  it "names a game whose deity lock expired without being released" do
    stuck = FactoryBot.create(:game, name: "stuck", deity_locked_until: 2.minutes.ago, deity_lock_token: "t")

    findings = AdminAnomalies.all

    expect(findings.map(&:game)).to eq([ stuck ])
    expect(findings.first.message).to include("never released")
  end

  it "says nothing of a lock that is free or still held" do
    FactoryBot.create(:game, name: "unlocked", deity_locked_until: nil)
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

    it "allows for the hours a game is closed" do
      nightly = { update_minutes: 60, next_update_at: 5.minutes.from_now,
                  settings: { "opens_utc_hour" => 13, "closes_utc_hour" => 3 } }
      running(name: "overnight", last_update_at: 11.hours.ago, **nightly)
      stalled = running(name: "stalled", last_update_at: 14.hours.ago, **nightly)

      expect(AdminAnomalies.all.map(&:game)).to eq([ stalled ])
    end

    it "says nothing of a game on time, within the grace period, or not running" do
      running(name: "ontime", update_minutes: 10, next_update_at: 5.minutes.from_now, last_update_at: 5.minutes.ago)
      running(name: "grace", next_update_at: (AdminAnomalies::UPDATE_GRACE - 1.minute).ago)
      FactoryBot.create(:game, name: "done", status: "finished", finished_at: 1.day.ago, next_update_at: 1.day.ago)

      expect(AdminAnomalies.all).to be_empty
    end
  end

  describe "backups that haven't reached R2" do
    def running(**attrs) = FactoryBot.create(:game, status: "running", next_update_at: 5.minutes.from_now, **attrs)

    it "names a running game whose last upload is older than several update intervals" do
      stale = running(name: "stale", update_minutes: 10, last_update_at: 5.minutes.ago,
                      backup_uploaded_at: (10 * AdminAnomalies::STALLED_INTERVALS + 1).minutes.ago)

      expect(AdminAnomalies.all.map(&:game)).to eq([ stale ])
      expect(AdminAnomalies.all.first.message).to include("no backup reached R2 since")
    end

    it "names a running game set up long enough ago that has never uploaded" do
      never = running(name: "never", update_minutes: 10, last_update_at: 5.minutes.ago, set_up_at: 2.hours.ago)

      expect(AdminAnomalies.all.map(&:game)).to eq([ never ])
      expect(AdminAnomalies.all.first.message).to eq("no backup has reached R2")
    end

    it "waits at least the minimum, however often the game updates" do
      running(name: "fast", update_minutes: 1, last_update_at: 30.seconds.ago,
              backup_uploaded_at: (AdminAnomalies::BACKUP_MINIMUM_WAIT - 1.minute).ago)

      expect(AdminAnomalies.all).to be_empty
    end

    it "assumes a daily interval for a game that doesn't record one" do
      running(name: "daily", update_minutes: nil, backup_uploaded_at: 2.days.ago)
      late = running(name: "late", update_minutes: nil, backup_uploaded_at: 4.days.ago)

      expect(AdminAnomalies.all.map(&:game)).to eq([ late ])
    end
  end
end
