require "rails_helper"

RSpec.describe GameEnder, type: :service do
  let(:game) { FactoryBot.create(:game, name: "alpha", status: "running") }

  describe "#call with no ending_rule" do
    it "does nothing" do
      game.update!(ending_rule: nil)

      expect(GameEnder.new(game).call).to be(false)
      expect(game.reload).to be_running
    end
  end

  describe "#call with admin_declared rule" do
    it "does not evaluate automatically — admin_declared is manual only" do
      game.update!(ending_rule: "admin_declared")

      expect(GameEnder.new(game).call).to be(false)
      expect(game.reload).to be_running
    end
  end

  describe "#call with scheduled rule" do
    it "finishes the game when the scheduled end time has passed" do
      game.update!(ending_rule: "scheduled")

      # Stub the ends_at check: GameEnder checks game.respond_to?(:ends_at, true)
      # and game.ends_at. Since ends_at doesn't exist as a column yet (Phase S
      # adds it), we stub it.
      allow(game).to receive(:respond_to?).and_call_original
      allow(game).to receive(:respond_to?).with(:ends_at, true).and_return(true)
      allow(game).to receive(:ends_at).and_return(1.hour.ago)
      allow_any_instance_of(GameEnder).to receive(:capture_standings).and_return(
        [ { number: 1, name: "Freedonia", status: "active" } ]
      )

      result = GameEnder.new(game).call

      expect(result).to be(true)
      expect(game.reload).to be_finished
      expect(game.ending_reason).to include("Scheduled end")
      expect(game.standings).to be_present
    end

    it "does not finish before the scheduled end time" do
      game.update!(ending_rule: "scheduled")

      allow(game).to receive(:respond_to?).and_call_original
      allow(game).to receive(:respond_to?).with(:ends_at, true).and_return(true)
      allow(game).to receive(:ends_at).and_return(1.hour.from_now)

      result = GameEnder.new(game).call

      expect(result).to be(false)
      expect(game.reload).to be_running
    end
  end

  describe "#call with last_standing rule" do
    it "finishes the game when one country holds all remaining sectors" do
      game.update!(ending_rule: "last_standing")

      FactoryBot.create(:country, game: game, number: 1)
      FactoryBot.create(:country, game: game, number: 2)

      ender = GameEnder.new(game)

      # Stub the gateway interactions
      allow(ender).to receive(:open_deity_session).and_return({ "id" => "session-1" })
      allow(ender).to receive(:close_deity_session).and_return(nil)

      # First call (read_nations): return two countries
      allow(ender).to receive(:read_nations).and_return(
        [
          { number: 1, name: "Freedonia", stat: "active" },
          { number: 2, name: "Sylvania", stat: "active" }
        ]
      )

      # Second call (count_sectors): country 1 has sectors, country 2 has none
      allow(ender).to receive(:count_sectors_per_country).and_return(
        { 1 => 50, 2 => 0 }
      )

      allow(ender).to receive(:capture_standings).and_return(
        [ { number: 1, name: "Freedonia", status: "active" } ]
      )

      result = ender.call

      expect(result).to be(true)
      expect(game.reload).to be_finished
      expect(game.ending_reason).to include("Last country standing")
      expect(game.ending_reason).to include("country 1")
    end

    it "does not finish when more than one country holds sectors" do
      game.update!(ending_rule: "last_standing")

      FactoryBot.create(:country, game: game, number: 1)
      FactoryBot.create(:country, game: game, number: 2)

      ender = GameEnder.new(game)

      allow(ender).to receive(:open_deity_session).and_return({ "id" => "session-1" })
      allow(ender).to receive(:close_deity_session).and_return(nil)
      allow(ender).to receive(:read_nations).and_return(
        [
          { number: 1, name: "Freedonia", stat: "active" },
          { number: 2, name: "Sylvania", stat: "active" }
        ]
      )
      allow(ender).to receive(:count_sectors_per_country).and_return(
        { 1 => 50, 2 => 30 }
      )

      result = ender.call

      expect(result).to be(false)
      expect(game.reload).to be_running
    end

    it "finishes when no countries hold any sectors" do
      game.update!(ending_rule: "last_standing")

      FactoryBot.create(:country, game: game, number: 1)
      FactoryBot.create(:country, game: game, number: 2)

      ender = GameEnder.new(game)

      allow(ender).to receive(:open_deity_session).and_return({ "id" => "session-1" })
      allow(ender).to receive(:close_deity_session).and_return(nil)
      allow(ender).to receive(:read_nations).and_return(
        [ { number: 1, name: "Freedonia", stat: "active" } ]
      )
      allow(ender).to receive(:count_sectors_per_country).and_return({ 1 => 0 })
      allow(ender).to receive(:capture_standings).and_return([])

      result = ender.call

      expect(result).to be(true)
      expect(game.reload).to be_finished
      expect(game.ending_reason).to include("No countries hold")
    end

    it "does not fire on a game that started with only one country" do
      game.update!(ending_rule: "last_standing")

      FactoryBot.create(:country, game: game, number: 1)

      ender = GameEnder.new(game)

      result = ender.call

      expect(result).to be(false)
      expect(game.reload).to be_running
    end
  end

  describe "a game that is not running" do
    it "does nothing for a pending game" do
      game.update!(status: "pending", ending_rule: "scheduled")

      expect(GameEnder.new(game).call).to be(false)
    end

    it "does nothing for an already-finished game" do
      game.update!(status: "finished", ending_rule: "scheduled", finished_at: Time.current)

      expect(GameEnder.new(game).call).to be(false)
    end
  end
end
