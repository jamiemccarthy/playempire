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
