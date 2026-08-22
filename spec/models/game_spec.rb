require "rails_helper"

RSpec.describe Game, type: :model do
  describe "the name" do
    it "has to be unique" do
      FactoryBot.create(:game, name: "alpha")

      expect(FactoryBot.build(:game, name: "alpha")).not_to be_valid
    end

    # It reaches the gateway as a URL path segment and names an Empire
    # container, so anything needing escaping is a problem somewhere.
    it "refuses characters that would need escaping in a path" do
      expect(FactoryBot.build(:game, name: "alpha/beta")).not_to be_valid
      expect(FactoryBot.build(:game, name: "Alpha")).not_to be_valid
      expect(FactoryBot.build(:game, name: "-alpha")).not_to be_valid
      expect(FactoryBot.build(:game, name: "alpha-2")).to be_valid
    end

    it "is what the game is known by in a URL" do
      expect(FactoryBot.build(:game, name: "alpha").to_param).to eq("alpha")
    end
  end

  describe "#btus_matter?" do
    # With BLITZ on, a country that cannot afford a command has its BTUs
    # refilled rather than the command refused, so the number in the prompt is
    # a limit nobody reaches. Showing it would be telling the player about a
    # constraint that isn't there.
    it "is false for a blitz, where BTUs are refilled rather than spent" do
      expect(FactoryBot.build(:game, blitz: true).btus_matter?).to be(false)
    end

    it "is true for an ordinary game" do
      expect(FactoryBot.build(:game, blitz: false).btus_matter?).to be(true)
    end
  end

  describe "defaults" do
    it "creates an ordinary game rather than a blitz, unlike Empire's own default" do
      expect(FactoryBot.create(:game).blitz).to be(false)
    end
  end

  describe "#country_for" do
    it "finds the country a user holds in this game" do
      game = FactoryBot.create(:game)
      user = FactoryBot.create(:user)
      country = FactoryBot.create(:country, game: game, user: user)

      expect(game.country_for(user)).to eq(country)
    end

    it "is nil for a user with no country here" do
      game = FactoryBot.create(:game)

      expect(game.country_for(FactoryBot.create(:user))).to be_nil
    end
  end
end
