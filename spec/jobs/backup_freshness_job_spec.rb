require "rails_helper"

# R-52
RSpec.describe BackupFreshnessJob, type: :job do
  let(:manager) { instance_double(ContainerManager) }

  before do
    allow(ContainerManager).to receive(:new).and_return(manager)
    allow(manager).to receive(:available?).and_return(true)
  end

  def make_game(name:, container_name:, next_update_at:)
    FactoryBot.create(:game,
      name: name,
      status: "running",
      container_name: container_name,
      set_up_at: Time.current,
      next_update_at: next_update_at,
      empire_host: "host",
      empire_port: 6665
    )
  end

  it "reports that nothing can be checked when Docker is unavailable" do
    allow(manager).to receive(:available?).and_return(false)
    allow(Rails.logger).to receive(:warn)
    allow(Sentry).to receive(:capture_message)
    expect(manager).not_to receive(:logs)

    described_class.perform_now

    expect(Rails.logger).to have_received(:warn).with(/Docker is unreachable/)
    expect(Sentry).to have_received(:capture_message).with(/Docker is unreachable/)
  end

  it "checks a game on a Kamal accessory through the container named by empire_host" do
    due = 10.minutes.ago
    FactoryBot.create(:game, name: "alpha", status: "running", container_name: nil,
                             empire_host: "playempire-empire-alpha", set_up_at: Time.current,
                             next_update_at: due)
    allow(manager).to receive(:logs)
      .with(container_name: "playempire-empire-alpha", since: (due - 1.minute).strftime("%Y-%m-%dT%H:%M:%S"))
      .and_return("empire-backup ok 20260913T040000Z\n")

    expect(Rails.logger).not_to receive(:warn)
    described_class.perform_now
    expect(manager).to have_received(:logs)
  end

  it "alerts for a running game with neither a container_name nor an empire_host" do
    FactoryBot.create(:game, name: "orphan", status: "running", container_name: nil, empire_host: nil)
    allow(Rails.logger).to receive(:warn)
    allow(Sentry).to receive(:capture_message)
    expect(manager).not_to receive(:logs)

    described_class.perform_now

    expect(Rails.logger).to have_received(:warn).with("[backup-freshness] orphan: no container to read logs from")
    expect(Sentry).to have_received(:capture_message).with(/orphan/)
  end

  it "does not alert when backup ok messages are present" do
    due = 10.minutes.ago
    game = make_game(name: "alpha", container_name: "playempire-game-1",
                     next_update_at: due)
    since = (due - 1.minute).strftime("%Y-%m-%dT%H:%M:%S")
    allow(manager).to receive(:logs)
      .with(container_name: "playempire-game-1", since: since)
      .and_return("empire-backup ok 20260913T142300Z\n")

    expect(Rails.logger).not_to receive(:warn)
    described_class.perform_now
  end

  it "alerts when a backup failure appears in the logs" do
    due = 10.minutes.ago
    game = make_game(name: "beta", container_name: "playempire-game-2",
                     next_update_at: due)
    since = (due - 1.minute).strftime("%Y-%m-%dT%H:%M:%S")
    allow(manager).to receive(:logs)
      .with(container_name: "playempire-game-2", since: since)
      .and_return("empire-backup failed 20260913T142000Z\n")

    expect(Rails.logger).to receive(:warn).with(/backup failure/)
    described_class.perform_now
  end

  it "alerts when no backup messages appear after a due update" do
    due = 10.minutes.ago
    game = make_game(name: "gamma", container_name: "playempire-game-3",
                     next_update_at: due)
    since = (due - 1.minute).strftime("%Y-%m-%dT%H:%M:%S")
    allow(manager).to receive(:logs)
      .with(container_name: "playempire-game-3", since: since)
      .and_return("some unrelated log output\n")

    expect(Rails.logger).to receive(:warn).with(/no backup message since update due/)
    described_class.perform_now
  end

  it "does not alert when the update is not due yet" do
    make_game(name: "delta", container_name: "playempire-game-4",
              next_update_at: 30.minutes.from_now)

    expect(manager).not_to receive(:logs)
    described_class.perform_now
  end

  it "does not alert within the grace period after the update is due" do
    make_game(name: "epsilon", container_name: "playempire-game-5",
              next_update_at: 3.minutes.ago)

    expect(manager).not_to receive(:logs)
    described_class.perform_now
  end

  # Once an update runs, the status refresh moves next_update_at to the
  # following one, so the check has to look back at last_update_at.
  it "checks the update that last ran while next_update_at names the following one" do
    ran = 10.minutes.ago
    game = make_game(name: "eta", container_name: "playempire-game-7",
                     next_update_at: 5.minutes.from_now)
    game.update!(last_update_at: ran)
    since = (ran - 1.minute).strftime("%Y-%m-%dT%H:%M:%S")
    allow(manager).to receive(:logs)
      .with(container_name: "playempire-game-7", since: since)
      .and_return("some unrelated log output\n")

    expect(Rails.logger).to receive(:warn).with(/no backup message since update due/)
    described_class.perform_now
  end

  it "does not check within the grace period after the last update ran" do
    game = make_game(name: "theta", container_name: "playempire-game-8",
                     next_update_at: 5.minutes.from_now)
    game.update!(last_update_at: 2.minutes.ago)

    expect(manager).not_to receive(:logs)
    described_class.perform_now
  end

  it "works for a long-term game with a daily update interval" do
    due = 2.hours.ago
    game = make_game(name: "zeta", container_name: "playempire-game-6",
                     next_update_at: due)
    since = (due - 1.minute).strftime("%Y-%m-%dT%H:%M:%S")
    allow(manager).to receive(:logs)
      .with(container_name: "playempire-game-6", since: since)
      .and_return("empire-backup ok 20260913T040000Z\n")

    expect(Rails.logger).not_to receive(:warn)
    described_class.perform_now
  end
end
