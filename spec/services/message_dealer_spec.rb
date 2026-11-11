require "rails_helper"

# R-43
RSpec.describe MessageDealer, type: :service do
  let(:game) { FactoryBot.create(:game) }
  let(:sender) { FactoryBot.create(:country, game: game) }
  let!(:ally) { FactoryBot.create(:country, game: game) }
  let!(:neutral) { FactoryBot.create(:country, game: game) }

  # A stand-in for RelationsRead: which countries are "the sender's allies"
  # is the dealer's client's choice, injected so this spec does not need a
  # live Empire. The empty array is the honest "no allies" answer.
  def allies(*countries)
    ->(_game, _sender) { countries }
  end

  describe "a direct message" do
    it "reaches exactly the named recipients, one delivery each" do
      message = MessageDealer.deliver(game:, sender:, kind: :direct, body: "psst", to: [ ally, neutral ])

      expect(message.deliveries.map(&:recipient)).to contain_exactly(ally, neutral)
    end

    it "raises when no recipient is named" do
      expect { MessageDealer.deliver(game:, sender:, kind: :direct, body: "psst", to: []) }
        .to raise_error(ArgumentError)
    end
  end

  describe "an announce message" do
    it "reaches every country in the game, not just the named ones" do
      message = MessageDealer.deliver(game:, sender:, kind: :announce, body: "meeting at dawn")

      expect(message.deliveries.map(&:recipient)).to contain_exactly(sender, ally, neutral)
    end
  end

  describe "a wall (allies) message" do
    it "reaches exactly the countries the allies reader reports" do
      message = MessageDealer.deliver(game:, sender:, kind: :wall, body: "hold the line",
                                      allies: allies(ally))

      expect(message.deliveries.map(&:recipient)).to contain_exactly(ally)
    end

    it "sends nothing when the sender has no allies, rather than going somewhere vague" do
      expect(MessageDealer.deliver(game:, sender:, kind: :wall, body: "anyone there?",
                                   allies: allies())).to be_nil
      expect(game.messages).to be_empty
    end
  end

  describe "blocking" do
    it "drops a country whose player has blocked the sender, keeping the rest" do
      Block.place(ally.user, sender.user)

      message = MessageDealer.deliver(game:, sender:, kind: :direct, body: "psst",
                                      to: [ ally, neutral ])

      expect(message.deliveries.map(&:recipient)).to contain_exactly(neutral)
    end

    it "drops a country the sender has blocked, equally mutual" do
      Block.place(sender.user, ally.user)

      message = MessageDealer.deliver(game:, sender:, kind: :direct, body: "psst",
                                      to: [ ally, neutral ])

      expect(message.deliveries.map(&:recipient)).to contain_exactly(neutral)
    end

    it "sends nothing at all when every recipient is blocked" do
      Block.place(ally.user, sender.user)
      Block.place(neutral.user, sender.user)

      expect(MessageDealer.deliver(game:, sender:, kind: :direct, body: "psst",
                                   to: [ ally, neutral ])).to be_nil
    end
  end

  describe "the message it makes" do
    it "records the sender, kind and body, and every delivery starts unread" do
      message = MessageDealer.deliver(game:, sender:, kind: :direct, body: "psst", to: [ ally ])

      expect(message.game).to eq(game)
      expect(message.sender).to eq(sender)
      expect(message.kind).to eq("direct")
      expect(message.body).to eq("psst")
      expect(message.deliveries).to all(be_unread)
    end

    it "keeps the names a direct message was addressed to, including any a block dropped" do
      Block.place(neutral.user, sender.user)

      message = MessageDealer.deliver(game:, sender:, kind: :direct, body: "psst", to: [ ally, neutral ])

      expect(message.addressed_to).to eq([ ally.name, neutral.name ])
      expect(message.deliveries.map(&:recipient)).to contain_exactly(ally)
    end

    it "keeps no names for an announcement" do
      message = MessageDealer.deliver(game:, sender:, kind: :announce, body: "hear ye")

      expect(message.addressed_to).to eq([])
    end

    it "frees the recipient list at send time, so a later change is invisible" do
      message = MessageDealer.deliver(game:, sender:, kind: :direct, body: "psst", to: [ ally ])
      message.deliveries.first.update!(read_at: Time.current)

      expect(message.deliveries.reload.map(&:read_at)).to all(be_present)
    end
  end
end
