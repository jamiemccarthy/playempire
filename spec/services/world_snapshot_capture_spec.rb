require "rails_helper"

RSpec.describe WorldSnapshotCapture, type: :model do
  let(:game) { FactoryBot.create(:game, status: "running", turn: 5) }

  def stub_tables
    {
      "sect" => [ { "xloc" => 0, "yloc" => 0, "owner" => 1 } ],
      "nat"  => [ { "cnum" => 1, "cname" => "Freedonia" } ],
      "ship" => [],
      "plane" => [],
      "land" => [],
      "nuke" => []
    }
  end

  describe "#call" do
    it "captures a snapshot when the game is running and has a turn" do
      session = { "id" => "test-session" }
      allow(EmpireGateway).to receive(:open_session).and_return(session)
      allow(EmpireGateway).to receive(:capture_world).and_return(stub_tables)
      allow(EmpireGateway).to receive(:close_session).and_return(true)

      result = described_class.new(game).call

      expect(result).to be true
      expect(WorldSnapshot.where(game: game, turn: 5)).to exist
      expect(EmpireGateway).to have_received(:capture_world).with(game: game.name, session_id: "test-session")
    end

    it "returns false when the game is not running" do
      game.update!(status: "pending")

      result = described_class.new(game).call

      expect(result).to be false
    end

    it "returns false when the game has no turn" do
      game.update!(turn: nil)

      result = described_class.new(game).call

      expect(result).to be false
    end

    it "returns false and logs when the gateway is unavailable" do
      allow(EmpireGateway).to receive(:open_session).and_raise(EmpireGateway::Unavailable, "down")

      result = described_class.new(game).call

      expect(result).to be false
      expect(WorldSnapshot.where(game: game)).not_to exist
    end

    it "closes the session even when capture fails" do
      session = { "id" => "test-session" }
      allow(EmpireGateway).to receive(:open_session).and_return(session)
      allow(EmpireGateway).to receive(:capture_world).and_raise(EmpireGateway::Error, "boom")
      allow(EmpireGateway).to receive(:close_session).and_return(true)

      described_class.new(game).call

      expect(EmpireGateway).to have_received(:close_session).with(game: game.name, session_id: "test-session")
    end
  end
end
