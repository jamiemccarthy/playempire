require "rails_helper"

RSpec.describe WorldSnapshotCaptureJob, type: :job do
  let!(:game) { FactoryBot.create(:game, status: "running", turn: 5, next_update_at: 5.minutes.ago) }

  def stub_tables
    {
      "sect" => [ { "xloc" => 0, "yloc" => 0, "owner" => 1 } ],
      "nat"  => [ { "cnum" => 1, "cname" => "Freedonia" } ],
      "ship" => [], "plane" => [], "land" => [], "nuke" => []
    }
  end

  # R-40
  describe "#perform" do
    it "captures a snapshot for a running game with a new turn" do
      session = { "id" => "s1" }
      allow(EmpireGateway).to receive(:open_session).and_return(session)
      allow(EmpireGateway).to receive(:capture_world).and_return(stub_tables)
      allow(EmpireGateway).to receive(:close_session).and_return(true)

      described_class.perform_now

      expect(WorldSnapshot.where(game: game, turn: 5)).to exist
    end

    # Within a minute of an update, the status refresh moves next_update_at to
    # the following one, so it is almost always in the future.
    it "captures a new turn while next_update_at names the following update" do
      game.update!(next_update_at: 9.minutes.from_now)
      allow(EmpireGateway).to receive(:open_session).and_return({ "id" => "s1" })
      allow(EmpireGateway).to receive(:capture_world).and_return(stub_tables)
      allow(EmpireGateway).to receive(:close_session).and_return(true)

      described_class.perform_now

      expect(WorldSnapshot.where(game: game, turn: 5)).to exist
    end

    it "skips a game that already has a snapshot for the current turn" do
      WorldSnapshot.create!(
        game: game, turn: 5, captured_at: Time.current, kind: :full,
        data: WorldSnapshot.gzip(JSON.generate(stub_tables))
      )

      allow(EmpireGateway).to receive(:open_session).and_return({ "id" => "should-not-be-called" })
      allow(EmpireGateway).to receive(:capture_world).and_raise("should not be called")

      described_class.perform_now

      # Only one snapshot for turn 5
      expect(WorldSnapshot.where(game: game, turn: 5).count).to eq(1)
      expect(EmpireGateway).not_to have_received(:capture_world)
    end

    it "skips a game with no turn" do
      game.update!(turn: nil)

      described_class.perform_now

      expect(WorldSnapshot.where(game: game)).not_to exist
    end

    it "continues processing other games when one fails" do
      failing_game = FactoryBot.create(:game, status: "running", turn: 3, next_update_at: 5.minutes.ago)
      allow(EmpireGateway).to receive(:open_session).and_raise(EmpireGateway::Unavailable, "down")

      described_class.perform_now

      # The job should not crash — it logs and continues
      expect(WorldSnapshot.where(game: failing_game)).not_to exist
    end
  end
end
