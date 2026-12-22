require "rails_helper"

RSpec.describe GameOrchestrator, type: :service do
  let(:options) { GameOptions.new(name: "beta", num_countries: 3) }

  subject(:orchestrator) { described_class.new(options) }

  # R-21
  describe "#call" do
    it "creates a pending Game row from the options" do
      orchestrator.call

      game = Game.find_by(name: "beta")
      expect(game).to be_present
      expect(game.status).to eq("pending")
      expect(game.world_x).to eq(72)
      expect(game.blitz).to be(false)
    end

    it "queues GameProvisionJob with the options rather than touching Docker" do
      expect(ContainerManager).not_to receive(:new)

      expect { orchestrator.call }
        .to have_enqueued_job(GameProvisionJob).with(kind_of(Game), options.to_h)
    end

    it "raises if the game already exists" do
      FactoryBot.create(:game, name: "beta")

      expect { orchestrator.call }.to raise_error(GameOrchestrator::Error, /already exists/)
    end

    it "refuses a name another admin created between the check and the insert" do
      allow(Game).to receive(:exists?).and_return(false)
      FactoryBot.create(:game, name: "beta")

      expect {
        expect { orchestrator.call }.to raise_error(GameOrchestrator::Error, "game 'beta' already exists")
      }.not_to have_enqueued_job(GameProvisionJob)
    end

    it "refuses a name the unique index rejects" do
      allow(Game).to receive(:create!).and_raise(ActiveRecord::RecordNotUnique)

      expect { orchestrator.call }.to raise_error(GameOrchestrator::Error, "game 'beta' already exists")
    end
  end
end
