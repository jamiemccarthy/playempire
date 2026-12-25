require "rails_helper"

# R-45
RSpec.describe Block, type: :model do
  let(:me) { FactoryBot.create(:user) }
  let(:other) { FactoryBot.create(:user) }

  describe ".between?" do
    it "is false when nobody has blocked anybody" do
      expect(Block.between?(me, other)).to be(false)
    end

    it "is true in either direction" do
      Block.create!(blocker: me, blocked: other)

      expect(Block.between?(me, other)).to be(true)
      expect(Block.between?(other, me)).to be(true)
    end
  end

  describe ".place" do
    it "records a block once, ignoring repeats" do
      described_class.place(me, other)
      described_class.place(me, other)

      expect(Block.count).to eq(1)
    end

    it "does nothing when another request placed the block first" do
      described_class.place(me, other)
      allow(Block).to receive(:between?).and_return(false)

      expect { described_class.place(me, other) }.not_to change(Block, :count)
    end

    it "does nothing when asked to block the same person" do
      expect { described_class.place(me, me) }.not_to change(Block, :count)
    end

    it "does nothing when either player is absent" do
      expect { described_class.place(nil, other) }.not_to change(Block, :count)
    end
  end

  describe ".remove" do
    it "clears a block regardless of which direction it was placed in" do
      described_class.place(me, other)
      described_class.remove(other, me)

      expect(Block.between?(me, other)).to be(false)
    end

    it "is a no-op when no block exists" do
      expect { described_class.remove(me, other) }.not_to raise_error
    end
  end

  it "applies in every game, not just the one the block was placed from" do
    first_game = FactoryBot.create(:game)
    second_game = FactoryBot.create(:game)
    FactoryBot.create(:country, game: first_game, user: me)
    FactoryBot.create(:country, game: first_game, user: other)
    my_country = FactoryBot.create(:country, game: second_game, user: me)
    other_country = FactoryBot.create(:country, game: second_game, user: other)

    described_class.place(me, other)

    message = MessageDealer.deliver(game: second_game, sender: my_country, kind: :direct,
                                    body: "hello", to: [ other_country ])
    expect(message).to be_nil
  end

  it "refuses a block between a user and themselves" do
    block = Block.new(blocker: me, blocked: me)

    expect(block).not_to be_valid
    expect(block.errors[:blocked]).to be_present
  end
end
