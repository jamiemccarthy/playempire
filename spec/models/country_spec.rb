require "rails_helper"

RSpec.describe Country, type: :model do
  describe "the Empire password" do
    # R-24
    it "is generated on create, so nothing has to remember to set one" do
      country = FactoryBot.create(:country)

      expect(country.empire_password).to be_present
      expect(country.empire_password.length).to eq(Country::EMPIRE_PASSWORD_LENGTH)
    end

    it "differs between countries" do
      passwords = Array.new(5) { FactoryBot.create(:country).empire_password }

      expect(passwords.uniq.size).to eq(5)
    end

    # Empire's representative field holds 19 characters, and the password
    # crosses the wire in clear text, so it has to be short enough to fit and
    # random enough that fitting doesn't matter.
    it "fits in Empire's representative field" do
      expect(Country::EMPIRE_PASSWORD_LENGTH).to be <= 19
    end

    it "leaves out characters that are hard to tell apart" do
      generated = Array.new(50) { Country.generate_empire_password }.join

      expect(generated).not_to match(/[ilIOo01]/)
    end

    it "is encrypted at rest" do
      country = FactoryBot.create(:country)
      stored = Country.connection.select_value(
        "SELECT empire_password FROM countries WHERE id = #{country.id}"
      )

      expect(stored).not_to include(country.empire_password)
    end

    it "can be rotated" do
      country = FactoryBot.create(:country)
      was = country.empire_password
      country.rotate_empire_password!

      expect(country.reload.empire_password).not_to eq(was)
    end
  end

  # R-24
  describe "a name with a word that begins with a listed one" do
    let(:player) { FactoryBot.create(:user) }

    before { Word.create!(kind: :serious, word: "darn") }

    it "is refused for a player's country, whichever word it is and whatever follows" do
      [ "Darn", "Old Darnland" ].each do |name|
        country = FactoryBot.build(:country, name: name, user: player)

        expect(country).not_to be_valid
        expect(country.errors[:name]).to eq([ "is not allowed. Choose a different one." ])
      end
      expect(FactoryBot.build(:country, name: "Mydarnland", user: player)).to be_valid
    end

    it "doesn't stop a country that already had it from being saved" do
      country = FactoryBot.create(:country, name: "Gosh")
      Word.create!(kind: :replaceable, word: "gosh")

      expect { country.reload.rotate_empire_password! }.to change { country.reload.empire_password }
    end
  end

  # R-24
  describe "the country number" do
    it "has to be unique within a game" do
      game = FactoryBot.create(:game)
      FactoryBot.create(:country, game: game, number: 3)

      expect(FactoryBot.build(:country, game: game, number: 3)).not_to be_valid
    end

    it "may repeat across games" do
      FactoryBot.create(:country, number: 3)

      expect(FactoryBot.build(:country, number: 3)).to be_valid
    end

    # 0 is the deity, which no player holds.
    it "refuses 0 and anything above Empire's country limit" do
      expect(FactoryBot.build(:country, number: 0)).not_to be_valid
      expect(FactoryBot.build(:country, number: 100)).not_to be_valid
    end
  end

  # R-24
  describe "one country per player per game" do
    it "refuses a second country for the same user in the same game" do
      game = FactoryBot.create(:game)
      user = FactoryBot.create(:user)
      FactoryBot.create(:country, game: game, user: user)

      expect(FactoryBot.build(:country, game: game, user: user)).not_to be_valid
    end
  end

  describe "#gateway_name" do
    # `coun` resolves a country with an exact strcmp against its name
    # (natbyname, src/lib/player/nat.c:39). There is no path that takes a
    # number, so the name is what the gateway has to send.
    it "is the country name, which is the only thing Empire will match" do
      expect(FactoryBot.build(:country, name: "Freedonia").gateway_name).to eq("Freedonia")
    end
  end

  # R-24
  describe "the country name" do
    it "is at most Country::NAME_LENGTH characters" do
      expect(FactoryBot.build(:country, name: "a" * Country::NAME_LENGTH)).to be_valid
      expect(FactoryBot.build(:country, name: "a" * (Country::NAME_LENGTH + 1))).not_to be_valid
    end

    it "is ASCII letters and digits in words separated by single spaces" do
      expect(FactoryBot.build(:country, name: "New Freedonia 2")).to be_valid
      [ "7 Seas", "Free-donia", "Free_donia", "Fr\u00e9edonia", %(Free"donia) ].each do |name|
        expect(FactoryBot.build(:country, name: name)).not_to be_valid, name
      end
    end

    it "squishes stray spaces rather than refusing them" do
      expect(FactoryBot.build(:country, name: "  New   Freedonia ").name).to eq("New Freedonia")
    end

    # Empire matches on the name alone, so a duplicate would make one of the
    # two countries unreachable.
    it "has to be unique within a game" do
      game = FactoryBot.create(:game)
      FactoryBot.create(:country, game: game, name: "Freedonia")

      expect(FactoryBot.build(:country, game: game, name: "Freedonia")).not_to be_valid
    end

    it "may repeat across games" do
      FactoryBot.create(:country, name: "Freedonia")

      expect(FactoryBot.build(:country, name: "Freedonia")).to be_valid
    end

    # Empire's own check spans every country including the deity, which is not
    # in this table and so is invisible to the uniqueness rule above.
    it "may not be the deity's name, in any casing" do
      expect(FactoryBot.build(:country, name: Game::DEITY_NAME)).not_to be_valid
      expect(FactoryBot.build(:country, name: "pogo")).not_to be_valid
    end
  end
end
