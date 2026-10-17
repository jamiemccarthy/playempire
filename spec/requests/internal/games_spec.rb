require "rails_helper"

RSpec.describe "Internal::GamesController", type: :request do
  let(:secret) { "shared-gateway-secret" }

  def headers(token: secret)
    token ? { "Authorization" => "Bearer #{token}" } : {}
  end

  before { allow(ENV).to receive(:[]).and_call_original }

  def with_secret(value)
    allow(ENV).to receive(:[]).with("EMPIRE_GATEWAY_SECRET").and_return(value)
  end

  describe "GET /internal/games/:game_name/connection" do
    it "returns the connection details for a game" do
      with_secret(secret)
      game = FactoryBot.create(:game, name: "alpha",
                                      empire_host: "playempire-empire-alpha",
                                      empire_port: 6665)

      get "/internal/games/alpha/connection", headers: headers

      expect(response).to have_http_status(:ok)
      body = JSON.parse(response.body)
      expect(body["name"]).to eq("alpha")
      expect(body["host"]).to eq("playempire-empire-alpha")
      expect(body["port"]).to eq(6665)
      expect(body["deity_password"]).to eq(Game::DEITY_STARTING_PASSWORD)
      expect(body["blitz"]).to be(false)
      expect(body["world_x"]).to eq(64)
      expect(body["world_y"]).to eq(32)
      expect(body["etu_per_update"]).to eq(60)
      expect(body["max_btus"]).to eq(640)
    end

    it "returns the rotated deity password once setup has run" do
      with_secret(secret)
      game = FactoryBot.create(:game, name: "alpha", deity_password: "rotated-secret")

      get "/internal/games/alpha/connection", headers: headers

      body = JSON.parse(response.body)
      expect(body["deity_password"]).to eq("rotated-secret")
    end

    it "answers 404 for a game that does not exist" do
      with_secret(secret)

      get "/internal/games/nope/connection", headers: headers

      expect(response).to have_http_status(:not_found)
    end

    it "defaults to localhost and 6665 when the game has no stored host or port" do
      with_secret(secret)
      FactoryBot.create(:game, name: "alpha")

      get "/internal/games/alpha/connection", headers: headers

      body = JSON.parse(response.body)
      expect(body["host"]).to eq("127.0.0.1")
      expect(body["port"]).to eq(6665)
    end

    describe "when the environment has no default host, as in production" do
      around do |example|
        original = Rails.application.config.x.empire_default_host
        Rails.application.config.x.empire_default_host = nil
        example.run
      ensure
        Rails.application.config.x.empire_default_host = original
      end

      it "answers 503 naming the game when it has no stored host" do
        with_secret(secret)
        FactoryBot.create(:game, name: "alpha")

        get "/internal/games/alpha/connection", headers: headers

        expect(response).to have_http_status(:service_unavailable)
        expect(JSON.parse(response.body)["error"]).to eq(
          "game alpha has no empire_host; set it to its Empire server's container name"
        )
      end

      it "still returns a stored host" do
        with_secret(secret)
        FactoryBot.create(:game, name: "alpha", empire_host: "playempire-empire-alpha")

        get "/internal/games/alpha/connection", headers: headers

        expect(response).to have_http_status(:ok)
        expect(JSON.parse(response.body)["host"]).to eq("playempire-empire-alpha")
      end
    end

    # R-13
    describe "authentication" do
      it "refuses a request with no Authorization header" do
        with_secret(secret)

        get "/internal/games/alpha/connection"

        expect(response).to have_http_status(:unauthorized)
      end

      it "refuses a request carrying the wrong secret" do
        with_secret(secret)

        get "/internal/games/alpha/connection", headers: headers(token: "wrong")

        expect(response).to have_http_status(:unauthorized)
      end

      it "refuses everything when no secret is configured" do
        with_secret(nil)

        get "/internal/games/alpha/connection", headers: headers(token: "")

        expect(response).to have_http_status(:unauthorized)
      end
    end

    it "still answers while the launch gate is down" do
      Flipper.disable(:f202608_launched)
      with_secret(secret)
      FactoryBot.create(:game, name: "alpha")

      get "/internal/games/alpha/connection", headers: headers

      expect(response).to have_http_status(:ok)
    end
  end

  describe "GET /internal/games/:game_name/capitals" do
    it "returns the capitals from the countries table for a set-up game" do
      with_secret(secret)
      game = FactoryBot.create(:game, name: "alpha", set_up_at: Time.current)
      FactoryBot.create(:country, game: game, number: 1, capital_x: 4, capital_y: 2)
      FactoryBot.create(:country, game: game, number: 2, capital_x: 8, capital_y: 6)

      get "/internal/games/alpha/capitals", headers: headers

      expect(response).to have_http_status(:ok)
      body = JSON.parse(response.body)
      expect(body["capitals"]).to eq([
        { "number" => 1, "x" => 4, "y" => 2 },
        { "number" => 2, "x" => 8, "y" => 6 }
      ])
    end

    it "answers 404 for a game that is not set up" do
      with_secret(secret)
      FactoryBot.create(:game, name: "alpha", set_up_at: nil)

      get "/internal/games/alpha/capitals", headers: headers

      expect(response).to have_http_status(:not_found)
    end

    it "answers 404 for a game that does not exist" do
      with_secret(secret)

      get "/internal/games/nope/capitals", headers: headers

      expect(response).to have_http_status(:not_found)
    end

    # R-13
    it "requires the shared secret" do
      with_secret(secret)

      get "/internal/games/alpha/capitals"

      expect(response).to have_http_status(:unauthorized)
    end
  end
end
