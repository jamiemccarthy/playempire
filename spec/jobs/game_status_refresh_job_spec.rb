require "rails_helper"

RSpec.describe GameStatusRefreshJob, type: :job do
  describe "#perform" do
    it "calls GameStatusRefresher for each running game" do
      game1 = FactoryBot.create(:game, status: "running", set_up_at: Time.current)
      game2 = FactoryBot.create(:game, status: "running", set_up_at: Time.current)
      pending_game = FactoryBot.create(:game, status: "pending", set_up_at: Time.current)

      refresher1 = instance_double(GameStatusRefresher)
      refresher2 = instance_double(GameStatusRefresher)

      allow(GameStatusRefresher).to receive(:new).with(game1).and_return(refresher1)
      allow(GameStatusRefresher).to receive(:new).with(game2).and_return(refresher2)
      allow(refresher1).to receive(:call)
      allow(refresher2).to receive(:call)

      described_class.perform_now

      expect(refresher1).to have_received(:call)
      expect(refresher2).to have_received(:call)
      expect(GameStatusRefresher).not_to have_received(:new).with(pending_game)
    end

    # R-137
    describe "choosing which games to read" do
      let!(:due) { running_game(turn: 4, next_update_at: 10.seconds.ago) }
      let!(:not_due) { running_game(turn: 4, next_update_at: 10.seconds.from_now) }
      let!(:no_turn) { running_game(turn: nil, next_update_at: 1.hour.from_now) }
      let!(:no_next_update) { running_game(turn: 4, next_update_at: nil) }

      def running_game(**attributes)
        FactoryBot.create(:game, status: "running", set_up_at: Time.current, **attributes)
      end

      def games_read
        read = []
        allow(GameStatusRefresher).to receive(:new) do |game|
          read << game
          instance_double(GameStatusRefresher, call: true)
        end
        yield
        read
      end

      it "reads the games whose update is due, or whose turn or next update isn't known" do
        expect(games_read { described_class.perform_now }).to contain_exactly(due, no_turn, no_next_update)
      end

      it "reads every running game when asked for all" do
        expect(games_read { described_class.perform_now(all: true) })
          .to contain_exactly(due, not_due, no_turn, no_next_update)
      end
    end

    it "continues to the next game when one raises" do
      game1 = FactoryBot.create(:game, status: "running", set_up_at: Time.current)
      game2 = FactoryBot.create(:game, status: "running", set_up_at: Time.current)

      refresher1 = instance_double(GameStatusRefresher)
      refresher2 = instance_double(GameStatusRefresher)

      allow(GameStatusRefresher).to receive(:new).with(game1).and_return(refresher1)
      allow(GameStatusRefresher).to receive(:new).with(game2).and_return(refresher2)
      allow(refresher1).to receive(:call).and_raise(StandardError, "boom")
      allow(refresher2).to receive(:call)

      described_class.perform_now

      expect(refresher2).to have_received(:call)
    end
  end
end
