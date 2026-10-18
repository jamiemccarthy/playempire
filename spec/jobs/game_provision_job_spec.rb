require "rails_helper"

RSpec.describe GameProvisionJob, type: :job do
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

    it "runs again later while the container is not ready" do
      provisioner = instance_double(GameProvisioner)
      allow(provisioner).to receive(:call).and_raise(GameProvisioner::NotReady, "booting")
      allow(GameProvisioner).to receive(:new).and_return(provisioner)

      expect { described_class.perform_now(game, options.to_h) }
        .to have_enqueued_job(described_class).with(game, options.to_h)
    end
  end
end
