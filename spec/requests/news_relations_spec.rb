require "rails_helper"

RSpec.describe "News and relations pane", type: :request do
  include ActiveSupport::Testing::TimeHelpers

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
  it "gives each headline when it happened, in UTC until the browser shows the viewer's zone" do
    news[1]["duration"] = 120
    get game_news_relations_path(game)
    items = Nokogiri::HTML5(response.body).css(".pe-away__headlines li[data-controller='local-time']")

    expect(items.map { |li| li["title"] }).to eq(
      [ "1970-01-01 00:03 UTC to 1970-01-01 00:05 UTC", "1970-01-01 00:01 UTC" ]
    )
    expect(items.first["data-local-time-datetime-value"]).to eq("1970-01-01T00:03:20Z")
    expect(items.first["data-local-time-until-value"]).to eq("1970-01-01T00:05:20Z")
    expect(items.last["data-local-time-until-value"]).to be_nil
  end

  # R-101
  it "says a country was claimed or renamed, which Empire credits to the deity" do
    news << { "actor" => 0, "action" => NewsHeadlines::NAME_CHANGE, "victim" => 0, "times" => 2, "duration" => 0,
              "time" => 300, "story" => [ "goes through a name change", "adopts a new country name" ] }
    get game_news_relations_path(game)

    expect(response.body).to include("A country is claimed or renamed (2 times)")
    expect(response.body).not_to include("Someone")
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
      .with(game: "alpha", country: "Freedonia", password: country.empire_password, journal_after: 0).once
    expect(EmpireGateway).to have_received(:news).with(game: "alpha", session_id: "sess-1")
    expect(EmpireGateway).to have_received(:own_relations).with(game: "alpha", session_id: "sess-1")
    expect(EmpireGateway).not_to receive(:relations)
  end

  # R-101
  it "still shows relations when the news cannot be read" do
    allow(EmpireGateway).to receive(:news).and_raise(EmpireGateway::Error, "boom")

    get game_news_relations_path(game)

    expect(response.body).to include("Headlines could not be read just now").and include("Sylvania: you allied")
  end

  # R-134
  it "answers a pane refresh past its rate limit with 429 and how long to wait, and a full page with an empty 204" do
    frame = { "Turbo-Frame" => "news-relations-pane" }

    freeze_time do
      12.times { get game_news_relations_path(game), headers: frame }
      expect(response).to have_http_status(:ok)
      get game_news_relations_path(game), headers: frame
      expect(response).to have_http_status(:too_many_requests)
      expect(response.headers["Retry-After"]).to eq(PaneRateLimit::RETRY_AFTER.to_i.to_s)

      get game_news_relations_path(game)
      expect(response).to have_http_status(:no_content)
    end
  end

  it "refuses a player with no country in the game, without opening a session" do
    other = FactoryBot.create(:user)
    delete session_path
    post session_path, params: { email_address: other.email_address, password: "passwordnjR5ywKTD9IX" }

    get game_news_relations_path(game)

    expect(response).to redirect_to(game_path(game))
  end
end

# The same pane against replies recorded from a real game, so the headlines
# and relations are worded from what Empire's news and relations tables
# really hold (the empire-server skill, testing-with-recorded-replies.md).
RSpec.describe "News and relations pane, from a real game", type: :request do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }

  # Numbered as the recording world numbered them, so Empire's country numbers
  # in news and relations name these rows.
  def play_as(name, replies, others: [])
    country = FactoryBot.create(:country, game: game, user: user, number: replies.country_number(name), name: name)
    others.each { |other| FactoryBot.create(:country, game: game, number: replies.country_number(other), name: other) }
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
    country
  end

  before { ActionController::Base.cache_store.clear }

  # R-101
  it "words a declaration of war with both countries' names, and shows the relation each holds" do
    replies = EmpireReplies.use(self, "news_relations/declares_war") do |world|
      world.country("Warmonger", "break")
      world.country("Target", "break")
      world.country("Warmonger", "declare war Target")
    end
    play_as("Warmonger", replies, others: [ "Target" ])

    get game_news_relations_path(game)

    page = Nokogiri::HTML5(response.body)
    headlines = page.css(".pe-away__headlines").first.css("li").map(&:text)
    expect(headlines).to include(a_string_matching(/\AWarmonger .*Target/))
    expect(response.body).to include("Target: you at war")
  end

  # R-101
  it "says plainly that both appear after leaving sanctuary" do
    replies = EmpireReplies.use(self, "news_relations/in_sanctuary")
    play_as("NewsSanctuary", replies)

    get game_news_relations_path(game)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Headlines appear once you leave sanctuary")
    expect(response.body).to include("Relations appear once you leave sanctuary")
  end
end
