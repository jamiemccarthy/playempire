require "rails_helper"

# R-33
RSpec.describe GameReconciler, type: :service do
  let(:containers) { [] }

  let(:lister) do
    double = double("ContainerLister")
    allow(double).to receive(:list).and_return(containers)
    double
  end

  subject(:reconciler) { described_class.new(container_lister: lister) }

  describe "when containers and games agree" do
    it "reports no drift" do
      game = FactoryBot.create(:game, name: "alpha", status: "running",
                                       empire_host: "empire-alpha", container_name: "empire-alpha")
      containers << {
        id: "abc123", labels: { "empire.game_id" => game.id.to_s }, status: "running"
      }

      reconciler.call

      expect(reconciler.drift).to be_empty
    end
  end

  describe "orphaned containers" do
    it "reports a container with no matching game row" do
      containers << {
        id: "orphan1", labels: { "empire.game_id" => "9999" }, status: "running"
      }

      reconciler.call

      expect(reconciler.drift.length).to eq(1)
      expect(reconciler.drift.first.kind).to eq(:orphaned_container)
      expect(reconciler.drift.first.container_id).to eq("orphan1")
      expect(reconciler.any_drift?).to be(true)
    end

    it "ignores containers without the empire label" do
      containers << {
        id: "unrelated", labels: { "other.label" => "true" }, status: "running"
      }

      reconciler.call

      expect(reconciler.drift).to be_empty
    end
  end

  describe "missing containers" do
    it "reports a game with no matching container" do
      FactoryBot.create(:game, name: "alpha", status: "running",
                                empire_host: "empire-alpha", container_name: "empire-alpha")

      reconciler.call

      expect(reconciler.drift.length).to eq(1)
      expect(reconciler.drift.first.kind).to eq(:missing_container)
      expect(reconciler.drift.first.game_name).to eq("alpha")
    end

    it "does not report games that have no container_name or empire_host" do
      FactoryBot.create(:game, name: "beta", status: "running",
                                empire_host: nil, container_name: nil)

      reconciler.call

      expect(reconciler.drift).to be_empty
    end

    it "does not report a game on a Kamal accessory, which has a host but no container_name" do
      FactoryBot.create(:game, name: "gamma", status: "running",
                                empire_host: "empire-gamma", container_name: nil)

      reconciler.call

      expect(reconciler.drift).to be_empty
    end
  end

  describe "status mismatches" do
    it "reports a running game with a stopped container" do
      game = FactoryBot.create(:game, name: "alpha", status: "running",
                                       empire_host: "empire-alpha", container_name: "empire-alpha")
      containers << {
        id: "abc", labels: { "empire.game_id" => game.id.to_s }, status: "exited"
      }

      reconciler.call

      expect(reconciler.drift.first.kind).to eq(:status_mismatch)
      expect(reconciler.drift.first.container_status).to eq("exited")
    end

    it "reports a finished game with a still-running container" do
      game = FactoryBot.create(:game, name: "alpha", status: "finished",
                                       empire_host: "empire-alpha", container_name: "empire-alpha",
                                       finished_at: Time.current)
      containers << {
        id: "abc", labels: { "empire.game_id" => game.id.to_s }, status: "running"
      }

      reconciler.call

      expect(reconciler.drift.first.kind).to eq(:status_mismatch)
    end

    it "does not report a stopped game with an exited container" do
      game = FactoryBot.create(:game, name: "alpha", status: "stopped",
                                       empire_host: "empire-alpha", container_name: "empire-alpha")
      containers << {
        id: "abc", labels: { "empire.game_id" => game.id.to_s }, status: "exited"
      }

      reconciler.call

      expect(reconciler.drift).to be_empty
    end
  end

  describe "multiple drifts" do
    it "reports all drifts at once" do
      FactoryBot.create(:game, name: "missing", status: "running",
                                empire_host: "empire-missing", container_name: "empire-missing")
      containers << { id: "orphan", labels: { "empire.game_id" => "8888" }, status: "running" }

      reconciler.call

      expect(reconciler.drift.length).to eq(2)
      kinds = reconciler.drift.map(&:kind)
      expect(kinds).to contain_exactly(:orphaned_container, :missing_container)
    end
  end
end
