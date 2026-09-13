require "rails_helper"

# Phase R: specs proving two games coexist without interference. The unique
# indexes on countries (game_id, name) and (game_id, number) are what make a
# second Game row a second real game rather than a second name for the same
# container. These specs exercise that boundary end to end.
RSpec.describe "Multiple games side by side", type: :model do
  describe "countries" do
    it "allows the same country name in two different games" do
      alpha = FactoryBot.create(:game, name: "alpha")
      beta = FactoryBot.create(:game, name: "beta")

      alpha_country = FactoryBot.create(:country, game: alpha, name: "Freedonia", number: 1)
      beta_country = FactoryBot.create(:country, game: beta, name: "Freedonia", number: 1)

      expect(alpha_country).to be_valid
      expect(beta_country).to be_valid
      expect(alpha.countries.find_by(name: "Freedonia")).to eq(alpha_country)
      expect(beta.countries.find_by(name: "Freedonia")).to eq(beta_country)
    end

    it "allows the same country number in two different games" do
      alpha = FactoryBot.create(:game, name: "alpha")
      beta = FactoryBot.create(:game, name: "beta")

      FactoryBot.create(:country, game: alpha, number: 5)
      FactoryBot.create(:country, game: beta, number: 5)

      expect(alpha.countries.where(number: 5).count).to eq(1)
      expect(beta.countries.where(number: 5).count).to eq(1)
    end

    it "allows the same user to hold a country in two different games" do
      alpha = FactoryBot.create(:game, name: "alpha")
      beta = FactoryBot.create(:game, name: "beta")
      user = FactoryBot.create(:user)

      alpha_country = FactoryBot.create(:country, game: alpha, user: user, number: 1)
      beta_country = FactoryBot.create(:country, game: beta, user: user, number: 1)

      expect(alpha_country).to be_valid
      expect(beta_country).to be_valid
      expect(user.countries.count).to eq(2)
    end
  end

  describe "connection details" do
    it "gives each game its own endpoint" do
      alpha = FactoryBot.create(:game, name: "alpha",
                                        empire_host: "empire-alpha-host",
                                        empire_port: 6665)
      beta = FactoryBot.create(:game, name: "beta",
                                       empire_host: "empire-beta-host",
                                       empire_port: 6666)

      expect(alpha.empire_host_or_default).to eq("empire-alpha-host")
      expect(alpha.empire_port_or_default).to eq(6665)
      expect(beta.empire_host_or_default).to eq("empire-beta-host")
      expect(beta.empire_port_or_default).to eq(6666)
    end
  end

  describe "the games list" do
    it "shows multiple running games" do
      alpha = FactoryBot.create(:game, name: "alpha", status: "running", set_up_at: Time.current)
      beta = FactoryBot.create(:game, name: "beta", status: "running", set_up_at: Time.current)
      FactoryBot.create(:game, name: "gamma", status: "pending", set_up_at: nil)

      running = Game.where(status: "running").where.not(set_up_at: nil).order(:name)

      expect(running.map(&:name)).to eq(%w[alpha beta])
    end
  end
end
