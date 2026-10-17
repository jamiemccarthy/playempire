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

      allow(refresher).to receive(:open_deity_session).and_return({ "id" => "session-1" })
      allow(refresher).to receive(:close_deity_session).and_return(nil)
      allow(refresher).to receive(:read_turn).with({ "id" => "session-1" }).and_return(42)
      allow(refresher).to receive(:read_next_update).with({ "id" => "session-1" }).and_return(1.hour.from_now.utc)

      expect { refresher.call }.to change { game.reload.turn }.from(nil).to(42)
      expect(game.reload.next_update_at).to be_present
    end

    def refresh(turn:)
      refresher = described_class.new(game.reload)
      allow(refresher).to receive_messages(
        open_deity_session: { "id" => "session-1" }, close_deity_session: nil,
        read_turn: turn, read_next_update: 8.minutes.from_now.utc
      )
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

      allow(refresher).to receive(:open_deity_session).and_return({ "id" => "session-1" })
      allow(refresher).to receive(:close_deity_session).and_return(nil)
      allow(refresher).to receive(:read_turn).and_raise(StandardError, "boom")

      refresher.call

      expect(refresher).to have_received(:close_deity_session).with({ "id" => "session-1" })
    end

    it "returns false when the deity session cannot be opened" do
      refresher = described_class.new(game)

      allow(refresher).to receive(:open_deity_session).and_return(nil)

      expect(refresher.call).to be false
    end

    it "returns false and logs when reading fails" do
      refresher = described_class.new(game)

      allow(refresher).to receive(:open_deity_session).and_return({ "id" => "session-1" })
      allow(refresher).to receive(:close_deity_session).and_return(nil)
      allow(refresher).to receive(:read_turn).and_raise(StandardError, "parse failed")

      expect(refresher.call).to be false
    end
  end

  describe "parsing xdump game output" do
    it "extracts the turn number from a deity xdump game response" do
      refresher = described_class.new(game)
      batch = {
        "lines" => [
          { "runs" => [ { "text" => "XDUMP game 1787531353" } ] },
          { "runs" => [ { "text" => "0 0 42 0 1787531300" } ] },
          { "runs" => [ { "text" => "/1" } ] }
        ]
      }

      allow(EmpireGateway).to receive(:run_command).and_return(batch)
      allow(refresher).to receive(:open_deity_session).and_return({ "id" => "s1" })
      allow(refresher).to receive(:close_deity_session).and_return(nil)
      allow(EmpireGateway).to receive(:close_session).and_return(true)

      turn = refresher.send(:read_turn, { "id" => "s1" })

      expect(turn).to eq(42)
    end
  end

  describe "parsing xdump updates output" do
    it "extracts the first update timestamp" do
      refresher = described_class.new(game)
      next_ts = 1.hour.from_now.to_i
      batch = {
        "lines" => [
          { "runs" => [ { "text" => "XDUMP updates 1787531353" } ] },
          { "runs" => [ { "text" => next_ts.to_s } ] },
          { "runs" => [ { "text" => (next_ts + 600).to_s } ] },
          { "runs" => [ { "text" => "/2" } ] }
        ]
      }

      allow(EmpireGateway).to receive(:run_command).and_return(batch)
      allow(refresher).to receive(:open_deity_session).and_return({ "id" => "s1" })
      allow(refresher).to receive(:close_deity_session).and_return(nil)
      allow(EmpireGateway).to receive(:close_session).and_return(true)

      result = refresher.send(:read_next_update, { "id" => "s1" })

      expect(result).to eq(Time.at(next_ts).utc)
    end

    it "returns nil when no updates are scheduled" do
      refresher = described_class.new(game)
      batch = {
        "lines" => [
          { "runs" => [ { "text" => "XDUMP updates 1787531353" } ] },
          { "runs" => [ { "text" => "/0" } ] }
        ]
      }

      allow(EmpireGateway).to receive(:run_command).and_return(batch)
      allow(refresher).to receive(:open_deity_session).and_return({ "id" => "s1" })
      allow(refresher).to receive(:close_deity_session).and_return(nil)
      allow(EmpireGateway).to receive(:close_session).and_return(true)

      result = refresher.send(:read_next_update, { "id" => "s1" })

      expect(result).to be_nil
    end
  end
end
