require "rails_helper"

RSpec.describe GameProvisionJob, type: :job do
  include ActiveSupport::Testing::TimeHelpers

  around do |example|
    travel_to(Time.utc(2026, 10, 20, 12, 0, 0)) { example.run }
  end

  let(:options) { GameOptions.new(name: "beta", num_countries: 3, starts_at: Time.utc(2026, 11, 1, 12)) }
  let(:game) { Game.create!(options.game_attributes) }

  # R-21
  describe "#perform" do
    it "provisions the game from options that went through the queue" do
      provisioner = instance_double(GameProvisioner, call: nil)
      received = nil
      allow(GameProvisioner).to receive(:new) { |_game, opts| received = opts; provisioner }

      # The round trip a queued job takes: serialized to the queue, then run.
      ActiveJob::Base.execute(described_class.new(game, options.to_h).serialize)

      expect(received.to_h).to eq(options.to_h)
      expect(provisioner).to have_received(:call)
    end

    it "keeps the stored start time when a run comes after it has passed" do
      received = nil
      allow(GameProvisioner).to receive(:new) { |_game, opts| received = opts; instance_double(GameProvisioner, call: nil) }
      queued = options.to_h

      travel_to(Time.utc(2026, 11, 2, 12, 0, 0))
      described_class.perform_now(game, queued)

      expect(received.starts_at).to eq(Time.utc(2026, 11, 1, 12))
    end

    it "runs again later while the container is not ready" do
      provisioner = instance_double(GameProvisioner)
      allow(provisioner).to receive(:call).and_raise(GameProvisioner::NotReady, "booting")
      allow(GameProvisioner).to receive(:new).and_return(provisioner)

      expect { described_class.perform_now(game, options.to_h) }
        .to have_enqueued_job(described_class).with(game, options.to_h)
    end
  end
end
