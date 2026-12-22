require "rails_helper"

# R-72
RSpec.describe GameEvaluationJob, type: :job do
  describe "#perform" do
    it "calls GameEnder for each running game, with or without an ending rule" do
      ruled = FactoryBot.create(:game, status: "running", ending_rule: "last_standing")
      unruled = FactoryBot.create(:game, status: "running", ending_rule: nil)
      pending_game = FactoryBot.create(:game, status: "pending", ending_rule: "last_standing")

      ender = instance_double(GameEnder, call: nil)
      allow(GameEnder).to receive(:new).and_return(ender)

      described_class.perform_now

      expect(GameEnder).to have_received(:new).with(ruled)
      expect(GameEnder).to have_received(:new).with(unruled)
      expect(GameEnder).not_to have_received(:new).with(pending_game)
      expect(ender).to have_received(:call).twice
    end

    it "continues to the next game when one raises" do
      first = FactoryBot.create(:game, status: "running", ending_rule: "last_standing")
      second = FactoryBot.create(:game, status: "running", ending_rule: "last_standing")

      failing = instance_double(GameEnder)
      allow(failing).to receive(:call).and_raise(RuntimeError, "boom")
      working = instance_double(GameEnder, call: nil)
      allow(GameEnder).to receive(:new).with(first).and_return(failing)
      allow(GameEnder).to receive(:new).with(second).and_return(working)

      described_class.perform_now

      expect(working).to have_received(:call)
    end
  end
end
