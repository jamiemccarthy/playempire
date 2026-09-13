require "rails_helper"

RSpec.describe "Games", type: :request do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha", set_up_at: Time.current) }

  def sign_in
    post session_path, params: { email_address: user.email_address, password: "password123" }
  end

  describe "GET the games list" do
    it "sends someone who is not signed in to sign in" do
      get games_path

      expect(response).to redirect_to(new_session_path)
    end

    it "offers a game with countries left to claim" do
      FactoryBot.create(:country, game: game, user: nil, number: 1, name: "Country1")
      sign_in

      get games_path

      expect(response.body).to include(game_claim_path(game))
      expect(response.body).to include("1 country")
    end

    it "offers the play page for a game the player is already in" do
      FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia",
                                  capital_x: 32, capital_y: 12)
      sign_in

      get games_path

      expect(response.body).to include(game_play_path(game))
      expect(response.body).to include("Freedonia")
      expect(response.body).not_to include(game_claim_path(game))
    end

    it "offers neither when the game is full" do
      FactoryBot.create(:country, game: game, user: FactoryBot.create(:user), number: 1)
      sign_in

      get games_path

      expect(response.body).to include("Full.")
      expect(response.body).not_to include(game_claim_path(game))
    end

    # A game whose world exists but whose countries do not is not playable yet,
    # and its claim page would have nothing to hand out.
    it "leaves out a game that has not been set up" do
      FactoryBot.create(:game, name: "pending-one", status: "pending", set_up_at: nil)
      sign_in

      get games_path

      expect(response.body).not_to include("pending-one")
    end

    it "shows a way to sign out" do
      sign_in

      get games_path

      expect(response.body).to include("Sign out")
    end

    it "shows finished games with their ending reason" do
      finished = FactoryBot.create(:game, name: "finished-game", status: "finished",
                                           finished_at: Time.current,
                                           ending_reason: "Scheduled end",
                                           standings: [ { "number" => 1, "name" => "Freedonia" } ])
      sign_in

      get games_path

      expect(response.body).to include("Finished")
      expect(response.body).to include("finished-game")
      expect(response.body).to include("Scheduled end")
      expect(response.body).to include("Freedonia")
    end

    it "shows a pending game with a reserve form" do
      pending = FactoryBot.create(:game, name: "pending-game", status: "pending",
                                          set_up_at: Time.current,
                                          starts_at: 2.days.from_now)
      FactoryBot.create(:country, game: pending, user: nil, number: 1, name: "Country1")
      sign_in

      get games_path

      expect(response.body).to include("Starting soon")
      expect(response.body).to include("pending-game")
      expect(response.body).to include("Reserve")
    end

    it "shows the player's existing reservation with a cancel button" do
      pending = FactoryBot.create(:game, name: "pending-game", status: "pending",
                                          set_up_at: Time.current,
                                          starts_at: 2.days.from_now)
      country = FactoryBot.create(:country, game: pending, user: nil, number: 1, name: "Country1")
      FactoryBot.create(:game_reservation, game: pending, user: user, country_name: "Freedonia")
      sign_in

      get games_path

      expect(response.body).to include("Freedonia")
      expect(response.body).to include("Cancel reservation")
      expect(response.body).not_to include("Reserve")
    end

    it "shows Full for a pending game with no seats left" do
      pending = FactoryBot.create(:game, name: "pending-game", status: "pending",
                                          set_up_at: Time.current,
                                          starts_at: 2.days.from_now)
      FactoryBot.create(:country, game: pending, user: nil, number: 1, name: "Country1")
      FactoryBot.create(:game_reservation, game: pending, user: FactoryBot.create(:user), country_name: "Freedonia")
      sign_in

      get games_path

      expect(response.body).to include("Full")
      expect(response.body).not_to include("Reserve")
    end
  end
end
