require "rails_helper"

# R-30
RSpec.describe GameStatusRefresher, type: :model do
  let(:game) { FactoryBot.create(:game, name: "test-game", status: "running", set_up_at: Time.current) }

  describe "#call" do
    it "returns false for a game that is not running" do
      pending_game = FactoryBot.create(:game, status: "pending", set_up_at: Time.current)
      refresher = described_class.new(pending_game)

      expect(refresher.call).to be false
    end

    it "opens a deity session, reads turn and next_update_at, and writes them to the game" do
      refresher = described_class.new(game)

      allow(DeitySession).to receive(:open).and_yield({ "id" => "session-1" })
      allow(refresher).to receive(:read_turn).with({ "id" => "session-1" }).and_return(42)
      allow(refresher).to receive(:read_next_update).with({ "id" => "session-1" }).and_return(1.hour.from_now.utc)

      expect { refresher.call }.to change { game.reload.turn }.from(nil).to(42)
      expect(game.reload.next_update_at).to be_present
    end

    def refresh(turn:)
      refresher = described_class.new(game.reload)
      allow(DeitySession).to receive(:open).and_yield({ "id" => "session-1" })
      allow(refresher).to receive_messages(read_turn: turn, read_next_update: 8.minutes.from_now.utc)
      refresher.call
    end

    it "records when an update ran once the turn advances" do
      scheduled = 2.minutes.ago.change(usec: 0)
      game.update!(turn: 41, next_update_at: scheduled)

      refresh(turn: 42)

      expect(game.reload.last_update_at).to eq(scheduled)
    end

    it "leaves last_update_at alone when the turn is first seen, or hasn't moved" do
      refresh(turn: 42)
      refresh(turn: 42)

      expect(game.reload.turn).to eq(42)
      expect(game.last_update_at).to be_nil
    end

    it "closes the session even when an error occurs" do
      refresher = described_class.new(game)

      allow(EmpireGateway).to receive(:open_session).and_return({ "id" => "session-1" })
      allow(EmpireGateway).to receive(:close_session).and_return(true)
      allow(refresher).to receive(:read_turn).and_raise(StandardError, "boom")

      refresher.call

      expect(EmpireGateway).to have_received(:close_session).with(game: game.name, session_id: "session-1")
    end

    it "returns false when the deity session cannot be opened" do
      refresher = described_class.new(game)

      allow(DeitySession).to receive(:open).and_raise(EmpireGateway::Error, "gateway down")

      expect(refresher.call).to be false
    end

    it "returns false and logs when reading fails" do
      refresher = described_class.new(game)

      allow(DeitySession).to receive(:open).and_yield({ "id" => "session-1" })
      allow(refresher).to receive(:read_turn).and_raise(StandardError, "parse failed")

      expect(refresher.call).to be false
    end
  end

  describe "reading a real game" do
    it "saves the turn and next update time Empire reports" do
      EmpireReplies.use(self, "game_status_refresher/reads_turn_and_next_update")

      expect(described_class.new(game).call).to be(true)

      expect(game.reload.turn).to be_a(Integer)
      expect(game.next_update_at).to be_a(ActiveSupport::TimeWithZone)
    end
  end
end
