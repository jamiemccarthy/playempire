require "rails_helper"

RSpec.describe Message, type: :model do
  let(:game) { FactoryBot.create(:game) }
  let(:sender) { FactoryBot.create(:country, game: game) }
  let(:recipient) { FactoryBot.create(:country, game: game) }

  describe "associations" do
    it "belongs to the game and the sending country" do
      message = Message.create!(game: game, sender: sender, kind: :direct, body: "hi")

      expect(message.game).to eq(game)
      expect(message.sender).to eq(sender)
      expect(sender.sent_messages).to include(message)
      expect(game.messages).to include(message)
    end

    it "destroys its deliveries when destroyed" do
      message = Message.create!(game: game, sender: sender, kind: :direct, body: "hi")
      message.deliveries.create!(recipient: recipient)

      expect { message.destroy! }.to change(MessageDelivery, :count).by(-1)
    end
  end

  describe "the kind" do
    it "is one of direct, announce or wall" do
      expect(Message.kinds).to match(announce: 1, direct: 0, wall: 2)
    end
  end

  it "requires a body" do
    expect(Message.new(game: game, sender: sender, kind: :direct, body: "")).not_to be_valid
  end

  # R-47
  describe "serious-list hits" do
    before { Word.create!(kind: :serious, word: "bastard") }

    it "records a serious word for moderation when a message stores one" do
      message = Message.create!(game: game, sender: sender, kind: :direct, body: "you BASTARD")

      expect(message.serious_matches.map(&:word)).to eq([ "bastard" ])
    end

    it "records the match in the same game" do
      message = Message.create!(game: game, sender: sender, kind: :direct, body: "yes bastard")

      expect(message.serious_matches.first.game).to eq(game)
    end

    it "records nothing for a replaceable-only message" do
      message = Message.create!(game: game, sender: sender, kind: :direct, body: "oh damn")

      expect(message.serious_matches).to be_empty
    end
  end
end
