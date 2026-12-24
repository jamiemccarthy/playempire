require "rails_helper"

RSpec.describe "Games", type: :request do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha", set_up_at: Time.current) }

  def sign_in
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  describe "GET the games list" do
    it "sends someone who is not signed in to sign in" do
      get games_path

      expect(response).to redirect_to(new_session_path)
    end

    # R-114
    it "offers a join form for a running game the player isn't in, while it is open" do
      FactoryBot.create(:country, game: game, user: nil, number: 1, name: "Country1")
      sign_in

      get games_path

      expect(response.body).to include("You aren't playing in this game.")
      expect(response.body).to include(%(action="#{game_join_path(game)}"))
    end

    # R-114
    it "says why a running game is closed once a country has left sanctuary" do
      FactoryBot.create(:country, game: game, user: nil, number: 1, name: "Country1")
      FactoryBot.create(:country, game: game, user: FactoryBot.create(:user), number: 2, name: "Freedonia",
                                  broke_sanctuary_at: Time.current)
      sign_in

      get games_path

      expect(response.body).not_to include(game_join_path(game))
      expect(response.body).to include("closed to new players: a country has left sanctuary")
    end

    it "offers the play page for a game the player is already in" do
      FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia",
                                  capital_x: 32, capital_y: 12)
      sign_in

      get games_path

      expect(response.body).to include(game_play_path(game))
      expect(response.body).to include("Freedonia")
    end

    it "shows a Map shortcut for a running game the player is in" do
      FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia",
                                  capital_x: 32, capital_y: 12)
      sign_in

      get games_path

      expect(response.body).to include("href=\"#{game_map_path(game)}\"")
    end

    # A game whose world exists but whose countries do not is not playable yet.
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

    it "shows the primary nav: Games and Forum" do
      sign_in

      get games_path

      expect(response.body).to include(forum_categories_path)
      expect(response.body).to include(games_path)
      expect(response.body).not_to include(admin_root_path)
    end

    it "adds Admin to the primary nav for an admin" do
      admin = FactoryBot.create(:user, admin: true)
      post session_path, params: { email_address: admin.email_address, password: "passwordnjR5ywKTD9IX" }

      get games_path

      expect(response.body).to include(admin_root_path)
    end

    # R-68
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

    it "shows a Timeline shortcut for a finished game" do
      finished = FactoryBot.create(:game, name: "finished-game", status: "finished",
                                          finished_at: Time.current)
      sign_in

      get games_path

      expect(response.body).to include("href=\"#{game_timeline_path(finished)}\"")
    end

    # R-68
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

    # R-175
    it "says players are emailed at the start and the end, when there is a game to play in" do
      sign_in
      FactoryBot.create(:game, name: "bravo", status: "finished", finished_at: 1.day.ago)
      get games_path
      expect(response.body).not_to include("we'll email you")

      FactoryBot.create(:game, name: "alpha", status: "pending", set_up_at: Time.current, starts_at: 1.day.from_now)
      get games_path
      expect(response.body).to include("we'll email you when the game starts and when it ends")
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

    it "shows world shape and update frequency for running games" do
      FactoryBot.create(:country, game: game, user: nil, number: 1, name: "Country1")
      sign_in

      get games_path

      expect(response.body).to include("64\u00d732")
      expect(response.body).to include("every 60 ETUs")
    end

    it "shows blitz in the world shape for a blitz game" do
      blitz_game = FactoryBot.create(:game, name: "blitz-game", blitz: true, set_up_at: Time.current)
      FactoryBot.create(:country, game: blitz_game, user: nil, number: 1, name: "Country1")
      sign_in

      get games_path

      expect(response.body).to include("blitz")
    end

    it "links each game name to its show page" do
      FactoryBot.create(:country, game: game, user: nil, number: 1, name: "Country1")
      sign_in

      get games_path

      expect(response.body).to include("href=\"#{game_path(game)}\"")
    end
  end

  describe "GET a game's show page" do
    it "sends someone who is not signed in to sign in" do
      get game_path(game)

      expect(response).to redirect_to(new_session_path)
    end

    it "shows the game name and status" do
      FactoryBot.create(:country, game: game, user: nil, number: 1, name: "Country1")
      sign_in

      get game_path(game)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("alpha")
      expect(response.body).to include("running")
    end

    # R-115
    it "shows the roster for a running game without any country's capital" do
      FactoryBot.create(:country, game: game, user: nil, number: 1, name: "Freedonia",
                                  capital_x: 10, capital_y: 5)
      FactoryBot.create(:country, game: game, user: nil, number: 2, name: "Ruritania",
                                  capital_x: 20, capital_y: 15)
      sign_in

      get game_path(game)

      expect(response.body).to include("Freedonia")
      expect(response.body).to include("Ruritania")
      expect(response.body).not_to include("10,5")
      expect(response.body).not_to include("20,15")
      expect(response.body).not_to include("Capital")
    end

    it "marks the player's own country" do
      FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia",
                                  capital_x: 10, capital_y: 5)
      sign_in

      get game_path(game)

      expect(response.body).to include("(you)")
    end

    it "shows a Play link for the player's country in a running game" do
      FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia")
      sign_in

      get game_path(game)

      expect(response.body).to include(game_play_path(game))
    end

    it "shows final standings for a finished game" do
      finished = FactoryBot.create(:game, name: "old-game", status: "finished",
                                           finished_at: Time.current,
                                           ending_reason: "Scheduled end",
                                           standings: [ { "number" => 1, "name" => "Freedonia" },
                                                        { "number" => 2, "name" => "Ruritania" } ])
      sign_in

      get game_path(finished)

      expect(response.body).to include("Standings")
      expect(response.body).to include("Freedonia")
      expect(response.body).to include("Ruritania")
    end

    # R-68
    it "lets a signed-out visitor read a finished game" do
      finished = FactoryBot.create(:game, name: "old-game", status: "finished",
                                           finished_at: Time.current)
      get game_path(finished)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("old-game")
    end

    # R-68
    it "still redirects a signed-out visitor away from a running game" do
      get game_path(game)

      expect(response).to redirect_to(new_session_path)
    end

    it "ranks standings by sectors owned at the final snapshot" do
      finished = FactoryBot.create(:game, name: "old-game", status: "finished",
                                           finished_at: Time.current)
      WorldSnapshot.capture!(game: finished, turn: 1, tables: {
        "sect" => [ { "xloc" => 1, "yloc" => 1, "owner" => 1, "effic" => 100 },
                    { "xloc" => 2, "yloc" => 1, "owner" => 1, "effic" => 100 },
                    { "xloc" => 3, "yloc" => 1, "owner" => 2, "effic" => 100 } ],
        "nat"  => [ { "cnum" => 1, "cname" => "Freedonia" },
                    { "cnum" => 2, "cname" => "Ruritania" } ]
      })
      sign_in

      get game_path(finished)

      expect(response.body).to include("2 sectors")
      expect(response.body).to include("1 sector")
      expect(response.body.index("Freedonia")).to be < response.body.index("Ruritania")
    end

    # R-176
    it "maps every sector of a finished game's world, with land nobody reached and each capital's name" do
      finished = FactoryBot.create(:game, name: "old-game", status: "finished", finished_at: Time.current)
      WorldSnapshot.capture!(game: finished, turn: 1, tables: {
        "sect" => [ { "xloc" => 0, "yloc" => 0, "des" => 5, "owner" => 1, "effic" => 100 },
                    { "xloc" => 2, "yloc" => 0, "des" => 0, "owner" => 0, "effic" => 0 },
                    { "xloc" => 4, "yloc" => 0, "des" => 4, "owner" => 0, "effic" => 0 } ],
        "nat"  => [ { "cnum" => 1, "cname" => "Freedonia", "xcap" => 0, "ycap" => 0 } ],
        "ship" => [ { "uid" => 1, "owner" => 1, "xloc" => 2, "yloc" => 0 } ]
      })

      get game_path(finished)

      map = Capybara.string(response.body).find(".pe-world__map")
      expect(map.all(".pe-world__sector").map { |sector| [ sector["data-glyph"], sector["data-owner"] ] })
        .to eq([ [ "c", "1" ], [ ".", "0" ], [ "-", "0" ] ])
      expect(map).to have_css(".pe-world__name", text: "Freedonia")
      expect(map).to have_css(".pe-world__unit", count: 1)
    end

    it "shows reservation form for a pending game with seats available" do
      pending_game = FactoryBot.create(:game, name: "pending-show", status: "pending",
                                               set_up_at: Time.current,
                                               starts_at: 2.days.from_now)
      FactoryBot.create(:country, game: pending_game, user: nil, number: 1, name: "Country1")
      sign_in

      get game_path(pending_game)

      expect(response.body).to include("Reserve")
    end

    it "shows the player's reservation for a pending game they reserved" do
      pending_game = FactoryBot.create(:game, name: "pending-show", status: "pending",
                                               set_up_at: Time.current,
                                               starts_at: 2.days.from_now)
      FactoryBot.create(:country, game: pending_game, user: nil, number: 1, name: "Country1")
      FactoryBot.create(:game_reservation, game: pending_game, user: user, country_name: "Freedonia")
      sign_in

      get game_path(pending_game)

      expect(response.body).to include("Freedonia")
      expect(response.body).to include("Cancel reservation")
    end

    # R-175
    describe "the note about email" do
      let(:note) { "We'll email you when the game" }

      it "is under the reservation form, and stays once the player has reserved" do
        sign_in
        game = FactoryBot.create(:game, name: "alpha", status: "pending", set_up_at: Time.current, starts_at: 1.day.from_now)
        FactoryBot.create(:country, game: game, user: nil, number: 1, name: "Country1")

        get game_path(game)
        expect(response.body).to include("#{note} starts and when it ends.")

        FactoryBot.create(:game_reservation, game: game, user: user, country_name: "Freedonia")
        get game_path(game)
        expect(response.body).to include("#{note} starts and when it ends.")
      end

      it "is left out when no seat is free" do
        sign_in
        game = FactoryBot.create(:game, name: "alpha", status: "pending", set_up_at: Time.current, starts_at: 1.day.from_now)

        get game_path(game)

        expect(response.body).to include("Full.")
        expect(response.body).not_to include(note)
      end

      it "names only the end under the join form, and goes once the game is closed to new players" do
        sign_in
        game = FactoryBot.create(:game, name: "alpha", status: "running", set_up_at: Time.current)
        FactoryBot.create(:country, game: game, user: nil, number: 1, name: "Country1")

        get game_path(game)
        expect(response.body).to include("#{note} ends.")

        FactoryBot.create(:country, game: game, user: FactoryBot.create(:user), number: 2, name: "Sylvania",
                                    broke_sanctuary_at: Time.current)
        get game_path(game)
        expect(response.body).not_to include(note)
      end
    end

    it "links back to the games list" do
      sign_in

      get game_path(game)

      expect(response.body).to include(games_path)
    end

    it "returns 404 for a game that does not exist" do
      sign_in

      get game_path("nonexistent")

      expect(response).to have_http_status(:not_found)
    end

    # R-118
    describe "naming players" do
      let(:other) { FactoryBot.create(:user, display_name: "Marquis Grey") }

      it "names no player while the game runs" do
        FactoryBot.create(:country, game: game, user: other, number: 2, name: "Ruritania")
        FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia")
        sign_in

        get game_path(game)

        expect(response.body).to include("Ruritania")
        expect(response.body).not_to include("Marquis Grey")
        expect(response.body).not_to include(user.display_name)
        expect(response.body).not_to include(other.email_address)
      end

      it "names each player beside their country once the game is finished" do
        finished = FactoryBot.create(:game, name: "old-game", status: "finished",
                                             finished_at: Time.current,
                                             standings: [ { "number" => 2, "name" => "Ruritania" },
                                                          { "number" => 1, "name" => "Freedonia" },
                                                          { "number" => 3, "name" => "Unclaimed" } ])
        FactoryBot.create(:country, game: finished, user: other, number: 2, name: "Ruritania")
        FactoryBot.create(:country, game: finished, user: FactoryBot.create(:user, display_name: nil),
                                    number: 1, name: "Freedonia")
        FactoryBot.create(:country, game: finished, user: nil, number: 3, name: "Unclaimed")

        get game_path(finished)

        expect(response.body).to include("Ruritania")
        expect(response.body).to include("played by Marquis Grey")
        expect(response.body.scan("played by").size).to eq(1)
        expect(response.body).not_to include(other.email_address)
      end
    end
  end
end
