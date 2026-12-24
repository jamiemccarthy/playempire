require "rails_helper"

RSpec.describe "Movies", type: :request do
  let(:game) { FactoryBot.create(:game, status: "running") }

  before do
    Flipper.enable(:f202608_launched)
    WorldSnapshot.capture!(game: game, turn: 3, tables: {
      "sect" => [ { "xloc" => 0, "yloc" => 0, "des" => 4, "owner" => 0, "effic" => 0 } ],
      "nat" => [], "ship" => [], "plane" => [], "land" => [], "nuke" => []
    })
  end

  def sign_in_as(user)
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  # R-42
  it "is a 404 for a player while the game is running" do
    sign_in_as(FactoryBot.create(:user))
    get game_movie_path(game)

    expect(response).to have_http_status(:not_found)
  end

  # R-42
  it "is a 404 for a signed-out visitor while the game is running" do
    get game_movie_path(game)

    expect(response).to have_http_status(:not_found)
  end

  # R-42
  it "is there for an admin while the game is running" do
    sign_in_as(FactoryBot.create(:user, :admin))
    get game_movie_path(game)

    expect(response).to have_http_status(:ok)
  end

  # R-42
  it "is there for anyone once the game is finished" do
    game.update!(status: "finished", finished_at: Time.current)
    get game_movie_path(game)

    expect(response.parsed_body["frames"].map { |frame| frame["turn"] }).to eq([ 3 ])
  end
end
