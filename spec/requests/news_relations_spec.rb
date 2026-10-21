require "rails_helper"

RSpec.describe "News and relations pane", type: :request do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia") }
  let!(:rival) { FactoryBot.create(:country, game: game, number: 2, name: "Sylvania") }
  let!(:stranger) { FactoryBot.create(:country, game: game, number: 3, name: "Ruritania") }
  let(:session) { { "id" => "sess-1", "phase" => "playing", "awaiting" => "command" } }

  let(:news) do
    [ { "actor" => 2, "action" => 28, "victim" => 3, "times" => 1, "duration" => 0, "time" => 100,
        "story" => [ "declares TOTAL WAR on %s", "x" ] },
      { "actor" => 1, "action" => 1, "victim" => 2, "times" => 2, "duration" => 0, "time" => 200,
        "story" => [ "sinks a ship of %s", "y" ] } ]
  end
  let(:relations) do
    [ { "uid" => 1, "relations" => [ "neutral", "neutral", "allied", nil ] },
      { "uid" => 2, "relations" => [ "neutral", "hostile", "neutral", nil ] },
      { "uid" => 3, "relations" => [ nil, nil, nil, nil ] } ]
  end

  before do
    ActionController::Base.cache_store.clear
    allow(EmpireGateway).to receive(:open_session).and_return(session)
    allow(EmpireGateway).to receive(:news).and_return(news)
    allow(EmpireGateway).to receive(:own_relations).and_return(relations)
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  # R-101
  it "lists the newest headlines first, worded with country names" do
    get game_news_relations_path(game)

    expect(response.body.index("Freedonia sinks a ship of Sylvania (2 times)"))
      .to be < response.body.index("Sylvania declares TOTAL WAR on Ruritania")
  end

  # R-101
  it "shows what this country holds toward each other country and what it holds back, unknown where masked" do
    get game_news_relations_path(game)

    expect(response.body).to include("Sylvania: you allied, they hostile")
    expect(response.body).to include("Ruritania: you unknown, they unknown")
  end

  # R-101
  it "reads news and relations from the player's own country session, never a deity's" do
    get game_news_relations_path(game)

    expect(EmpireGateway).to have_received(:open_session)
      .with(game: "alpha", country: "Freedonia", password: country.empire_password).once
    expect(EmpireGateway).to have_received(:news).with(game: "alpha", session_id: "sess-1")
    expect(EmpireGateway).to have_received(:own_relations).with(game: "alpha", session_id: "sess-1")
    expect(EmpireGateway).not_to receive(:relations)
  end

  # R-101
  it "says plainly that both appear after leaving sanctuary" do
    allow(EmpireGateway).to receive(:news).and_raise(EmpireGateway::SanctuaryBlocked)
    allow(EmpireGateway).to receive(:own_relations).and_raise(EmpireGateway::SanctuaryBlocked)

    get game_news_relations_path(game)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Headlines appear once you leave sanctuary")
    expect(response.body).to include("Relations appear once you leave sanctuary")
  end

  # R-101
  it "still shows relations when the news cannot be read" do
    allow(EmpireGateway).to receive(:news).and_raise(EmpireGateway::Error, "boom")

    get game_news_relations_path(game)

    expect(response.body).to include("Headlines could not be read just now").and include("Sylvania: you allied")
  end

  it "refuses a player with no country in the game, without opening a session" do
    other = FactoryBot.create(:user)
    delete session_path
    post session_path, params: { email_address: other.email_address, password: "passwordnjR5ywKTD9IX" }

    get game_news_relations_path(game)

    expect(response).to redirect_to(game_path(game))
  end
end
