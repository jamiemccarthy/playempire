require "rails_helper"

RSpec.describe Report, type: :model do
  let(:game) { FactoryBot.create(:game) }
  let(:sender) { FactoryBot.create(:country, game: game) }
  let(:reporter) { FactoryBot.create(:user) }

  describe ".capture" do
    it "snapshots the message's body and sender so it outlives the message" do
      message = Message.create!(game: game, sender: sender, kind: :direct, body: "offensive text")

      report = Report.capture(message: message, reporter: reporter)
      message.destroy!

      expect(report.reload.body).to eq("offensive text")
      expect(report.sender_name).to eq(sender.name)
      expect(report.game).to eq(game)
      expect(report.reporter).to eq(reporter)
    end

    it "keeps a reference to the message while it still exists" do
      message = Message.create!(game: game, sender: sender, kind: :direct, body: "hello")

      expect(Report.capture(message: message, reporter: reporter).message).to eq(message)
    end
  end
end
