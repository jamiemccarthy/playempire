require "rails_helper"

RSpec.describe "Timelines", type: :request do
  let(:running_game) { FactoryBot.create(:game, status: "running") }
  let(:admin) { FactoryBot.create(:user, :admin) }
  let(:player) { FactoryBot.create(:user) }

  def sign_in_as(user)
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  # A finished game with two snapshots and one command on each turn.
  def finished_game_with_history
    game = FactoryBot.create(:game, status: "finished", finished_at: Time.current, name: "alpha")
    country = FactoryBot.create(:country, game: game, name: "Freedonia")
    snapshot = WorldSnapshot.capture!(
      game: game, turn: 1,
      tables: { "sect" => [ { "xloc" => 0, "yloc" => 0, "owner" => 1 } ],
                "nat" => [ { "cnum" => 1, "cname" => "Freedonia" } ],
                "ship" => [], "plane" => [], "land" => [], "nuke" => [] }
    )
    snapshot.update_column(:captured_at, Time.utc(2026, 9, 23, 10, 0, 0))
    WorldSnapshot.capture!(
      game: game, turn: 2,
      tables: { "sect" => [ { "xloc" => 0, "yloc" => 0, "owner" => 2 } ],
                "nat" => [ { "cnum" => 2, "cname" => "Sylvania" } ],
                "ship" => [], "plane" => [], "land" => [], "nuke" => [] }
    )

    Command.create!(game: game, country: country, sequence: 1,
                    issued_at: Time.utc(2026, 9, 23, 10, 5, 0), turn: 1, command: "census",
                    output: Command.gzip(JSON.generate([ { kind: "data", runs: [ { text: "ok", highlight: false } ] } ])))
    Command.create!(game: game, country: country, sequence: 2,
                    issued_at: Time.utc(2026, 9, 23, 10, 6, 0), turn: 2, command: "move 5 5",
                    output: Command.gzip(JSON.generate([ { kind: "data", runs: [ { text: "ok", highlight: false } ] } ])))
    game
  end

  # R-42
  describe "visibility" do
    it "returns 404 for a non-admin when the game is running" do
      sign_in_as(player)
      get game_timeline_path(running_game)

      expect(response).to have_http_status(:not_found)
    end

    it "returns 200 for an admin when the game is running" do
      sign_in_as(admin)
      get game_timeline_path(running_game)

      expect(response).to have_http_status(:ok)
    end

    it "returns 404 for an unauthenticated visitor when the game is running" do
      get game_timeline_path(running_game)

      expect(response).to have_http_status(:not_found)
    end

    it "returns 200 for anyone when the game is finished" do
      game = finished_game_with_history

      get game_timeline_path(game)

      expect(response).to have_http_status(:ok)
    end
  end

  # R-47
  it "masks listed words in the commands, replaceable ones only while the reader's mask is on" do
    game = finished_game_with_history
    Word.create!(kind: :replaceable, word: "damn")
    Word.create!(kind: :serious, word: "bastard")
    Command.last.update!(command: "damn bastard")

    get game_timeline_path(game)
    expect(Capybara.string(response.body)).to have_css("code", exact_text: "XXXX XXXXXXX")

    player.update!(mask_language: false)
    sign_in_as(player)
    get game_timeline_path(game)
    expect(Capybara.string(response.body)).to have_css("code", exact_text: "damn XXXXXXX")
  end

  describe "the replay page" do
    it "defaults to the latest turn" do
      game = finished_game_with_history

      get game_timeline_path(game)
      page = Capybara.string(response.body)

      expect(page).to have_content("Turn 2 of 2")
    end

    it "renders the map and the commands for the selected turn" do
      game = finished_game_with_history

      get game_timeline_path(game, turn: 1)
      page = Capybara.string(response.body)

      expect(page).to have_content("Turn 1 of 2")
      expect(page).to have_content("census")
      expect(page).not_to have_content("move 5 5")
    end

    it "clamps an out-of-range turn to the latest" do
      game = finished_game_with_history

      get game_timeline_path(game, turn: 99)

      expect(Capybara.string(response.body)).to have_content("Turn 2 of 2")
    end

    it "goes back to the last captured turn when the one asked for is missing" do
      game = finished_game_with_history
      WorldSnapshot.find_by!(game: game, turn: 2).update_column(:turn, 5)

      get game_timeline_path(game, turn: 4)

      expect(Capybara.string(response.body)).to have_content("Turn 1 of 5")
    end

    it "answers the replay's request for a turn's commands with those alone" do
      game = finished_game_with_history

      get game_timeline_path(game, turn: 1), headers: { "Turbo-Frame" => "timeline-commands" }

      expect(response.body).to include("census")
      expect(response.body).not_to include("pe-world")
    end

    it "says so when the game has no history" do
      game = FactoryBot.create(:game, status: "finished", finished_at: Time.current)

      get game_timeline_path(game)

      expect(response.body).to include("No history recorded for this game yet.")
    end
  end
end
