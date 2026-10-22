require "rails_helper"

RSpec.describe "Joining a running game", type: :request do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha", set_up_at: Time.current) }
  let!(:free_country) { FactoryBot.create(:country, game: game, user: nil, number: 1, name: "Country1") }
  let(:claim) { instance_double(CountryClaim) }

  def sign_in
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  def join(name = "Freedonia")
    post game_join_path(game), params: { join: { country_name: name } }
  end

  before do
    allow(CountryClaim).to receive(:new).and_return(claim)
    allow(claim).to receive(:call) { free_country.update!(user: user, name: "Freedonia", claimed_at: Time.current) && free_country }
    sign_in
  end

  # R-114
  describe "the join rule" do
    it "claims a free country at once while no country has left sanctuary, and opens the play page" do
      join

      expect(CountryClaim).to have_received(:new).with(game: game, user: user, name: "Freedonia")
      expect(response).to redirect_to(game_play_path(game))
      expect(game.country_for(user)).to eq(free_country)
    end

    it "refuses once any country in the game has left sanctuary, and claims nothing" do
      FactoryBot.create(:country, game: game, user: FactoryBot.create(:user), number: 2, name: "Sylvania",
                                  broke_sanctuary_at: Time.current)

      join

      expect(CountryClaim).not_to have_received(:new)
      expect(response).to redirect_to(games_path)
      expect(flash[:alert]).to eq("alpha is closed to new players: a country has left sanctuary.")
    end

    it "refuses when no country is free" do
      free_country.update!(user: FactoryBot.create(:user), name: "Taken")

      join

      expect(CountryClaim).not_to have_received(:new)
      expect(flash[:alert]).to eq("alpha is full.")
    end

    it "sends a pending game's players to reserve instead" do
      game.update!(status: "pending")

      join

      expect(CountryClaim).not_to have_received(:new)
      expect(flash[:alert]).to eq("alpha isn't running.")
    end

    it "shows the claim's own reason when the server refuses the name" do
      allow(claim).to receive(:call).and_raise(CountryClaim::NameRejected, "Name already in use")

      join

      expect(response).to redirect_to(games_path)
      expect(flash[:alert]).to eq("Name already in use")
      expect(game.country_for(user)).to be_nil
    end
  end
end
