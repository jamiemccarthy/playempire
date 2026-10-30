require "rails_helper"

RSpec.describe "While you were away", type: :request do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha", turn: 43) }
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia") }
  let!(:rival) { FactoryBot.create(:country, game: game, number: 2, name: "Sylvania") }
  let(:session) { { "id" => "sess-1", "phase" => "playing", "awaiting" => "command" } }
  let(:away_since) { Time.utc(2026, 10, 20, 8, 0, 0) }

  def sign_in
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  def deliver_message(from:, at:)
    message = Message.create!(game: game, sender: from, kind: :direct, body: "hello")
    MessageDelivery.create!(message: message, recipient: country, created_at: at)
  end

  before do
    ActionController::Base.cache_store.clear
    allow(EmpireGateway).to receive(:open_session).and_return(session)
    sign_in
  end

  describe "the summary on the play page" do
    before { country.update_columns(last_seen_turn: 40, last_seen_at: away_since) }

    # R-102
    it "names the turns missed in its heading, not as news of its own" do
      deliver_message(from: rival, at: away_since + 1.hour)

      get game_play_path(game)

      expect(response.body).to include("While you were away").and include("(turns 41–43)")
      expect(response.body).not_to include("since you were last here")
    end

    # R-102
    it "names a single missed turn by itself" do
      country.update_columns(last_seen_turn: 42)

      get game_play_path(game)

      expect(response.body).to include("(turn 43)")
    end

    # R-102
    it "counts the messages that arrived since, from others only, and shows the summary for them" do
      deliver_message(from: rival, at: away_since + 1.hour)
      deliver_message(from: rival, at: away_since + 2.hours)
      deliver_message(from: rival, at: away_since - 1.hour)
      deliver_message(from: country, at: away_since + 3.hours)

      get game_play_path(game)

      expect(response.body).to include("2 messages arrived")
      expect(Nokogiri::HTML5(response.body).at_css("section.pe-away")["class"]).not_to include("pe-away--quiet")
    end

    # R-102
    it "says nothing about messages when none arrived, and waits for headlines before showing" do
      get game_play_path(game)

      section = Nokogiri::HTML5(response.body).at_css("section.pe-away")
      expect(section.text).not_to match(/message|news/i)
      expect(section["class"]).to include("pe-away--quiet")
    end

    # R-102
    it "loads the headlines once, after the other panes, from the time the player was last seen" do
      get game_play_path(game)

      expect(response.body).to include(%(id="away-headlines"))
      expect(response.body).to include(game_away_headlines_path(game, since: away_since.to_i))
      expect(response.body).to include("data-pane-once")
    end

    it "does not come back on the next load, because the visit is recorded" do
      get game_play_path(game)
      get game_play_path(game)

      expect(response.body).not_to include("While you were away")
      expect(country.reload.last_seen_turn).to eq(43)
    end
  end

  describe "when nothing was missed" do
    # R-102
    it "shows no summary on a first visit, and records the visit" do
      get game_play_path(game)

      expect(response.body).not_to include("While you were away")
      expect(country.reload.last_seen_turn).to eq(43)
      expect(country.last_seen_at).to be_within(1.minute).of(Time.current)
    end

    # R-102
    it "shows no summary when the last seen turn is the game's current turn" do
      country.update_columns(last_seen_turn: 43, last_seen_at: away_since)
      deliver_message(from: rival, at: away_since + 1.hour)

      get game_play_path(game)

      expect(response.body).not_to include("While you were away")
      expect(response.body).not_to include("away-headlines")
    end
  end

  describe "the page staying open" do
    # R-102
    it "moves the last seen turn up to the game's turn, so an update watched live is not missed" do
      country.update_columns(last_seen_turn: 40, last_seen_at: away_since)

      post game_play_seen_path(game)

      expect(response).to have_http_status(:no_content)
      expect(country.reload.last_seen_turn).to eq(43)
      expect(country.last_seen_at).to be_within(1.minute).of(Time.current)
    end

    it "does not record a visit for someone with no country in the game" do
      other = FactoryBot.create(:game, name: "beta", turn: 5)

      post game_play_seen_path(other)

      expect(response).to redirect_to(game_path(other))
    end
  end

  describe "the headlines" do
    let(:items) do
      [
        { "actor" => 1, "action" => 28, "victim" => 2, "times" => 1, "duration" => 0,
          "time" => (away_since + 1.hour).to_i, "story" => [ "declares TOTAL WAR on %s", "x" ] },
        { "actor" => 2, "action" => 1, "victim" => 1, "times" => 3, "duration" => 0,
          "time" => (away_since + 2.hours).to_i, "story" => [ "infantry capture %s territory", "y" ] },
        { "actor" => 2, "action" => 4, "victim" => 3, "times" => 1, "duration" => 0,
          "time" => (away_since + 2.hours).to_i, "story" => [ "sends a telegram to %s", "z" ] },
        { "actor" => 2, "action" => 1, "victim" => 1, "times" => 1, "duration" => 0,
          "time" => (away_since - 1.hour).to_i, "story" => [ "infantry capture %s territory", "y" ] }
      ]
    end

    # R-102
    it "lists the news items naming the country since the player was last seen, from the player's own session" do
      expect(EmpireGateway).to receive(:news).with(game: "alpha", session_id: "sess-1").and_return(items)

      get game_away_headlines_path(game, since: away_since.to_i)

      expect(response.body).to include("Freedonia declares TOTAL WAR on Sylvania")
      expect(response.body).to include("Sylvania infantry capture Freedonia territory (3 times)")
      expect(response.body).not_to include("telegram")
      expect(response.body.scan("infantry capture").size).to eq(1)
    end

    # R-102
    it "comes back empty when no headlines name the country, when the gateway refuses, and in sanctuary" do
      [ -> { allow(EmpireGateway).to receive(:news).and_return([]) },
        -> { allow(EmpireGateway).to receive(:news).and_raise(EmpireGateway::Unavailable) },
        -> { allow(EmpireGateway).to receive(:news).and_raise(EmpireGateway::SanctuaryBlocked) } ].each do |stub|
        stub.call
        ActionController::Base.cache_store.clear

        get game_away_headlines_path(game, since: away_since.to_i)

        expect(response).to have_http_status(:ok)
        expect(Nokogiri::HTML5(response.body).at_css("turbo-frame#away-headlines").text.strip).to eq("")
      end
    end
  end
end
