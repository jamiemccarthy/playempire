require "rails_helper"

RSpec.describe "Nations", type: :request do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia") }
  let(:session) { { "id" => "sess-1", "phase" => "playing", "awaiting" => "command" } }

  let(:nation) do
    {
      "country" => { "money" => 27487, "tech" => 0.0, "research" => 0.0, "education" => 0.0,
                     "happiness" => 0.0, "btu" => 640, "milreserve" => 0, "login" => 1_787_531_353 },
      "ships" => [
        { "uid" => 1, "owner" => 1, "xloc" => 16, "yloc" => 8, "type" => 0, "type_name" => "fb   fishing boat",
         "effic" => 100, "mobil" => 50, "name" => "Nellie" }
      ],
      "planes" => [], "land" => [], "nukes" => []
    }
  end

  def sign_in
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  before do
    ActionController::Base.cache_store.clear
    allow(EmpireGateway).to receive(:open_session).and_return(session)
  end

  describe "GET the nation page" do
    it "sends someone who is not signed in to sign in" do
      get game_nation_path(game)

      expect(response).to redirect_to(new_session_path)
    end

    # R-79
    it "opens the country's own session and renders the summary and roster" do
      expect(EmpireGateway).to receive(:nation)
        .with(game: "alpha", session_id: "sess-1")
        .and_return(nation)
      sign_in

      get game_nation_path(game)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("27,487")
      expect(response.body).to include("Nellie")
      expect(response.body).to include("No planes built yet")
    end

    it "leaves BTUs to the readout beside the command field" do
      allow(EmpireGateway).to receive(:nation).and_return(nation)
      sign_in

      get game_nation_path(game)

      expect(response.body).not_to include("BTU")
    end

    # R-17
    it "sends the player back to play with guidance when sanctuary blocks the nation page" do
      allow(EmpireGateway).to receive(:nation)
        .and_raise(EmpireGateway::SanctuaryBlocked, "This country has not broken sanctuary yet.")
      sign_in

      get game_nation_path(game)

      expect(response).to redirect_to(game_play_path(game))
      expect(flash[:alert]).to match(/break/i)
    end

    it "tells the player when the gateway is not answering" do
      allow(EmpireGateway).to receive(:nation)
        .and_raise(EmpireGateway::Unavailable, "The game server is not responding.")
      sign_in

      get game_nation_path(game)

      expect(response).to redirect_to(game_play_path(game))
      expect(flash[:alert]).to match(/not responding/)
    end

    it "sends a player with no country in that game to the game's page" do
      other = FactoryBot.create(:user)
      post session_path, params: { email_address: other.email_address, password: "passwordnjR5ywKTD9IX" }

      get game_nation_path(game)

      expect(response).to redirect_to(game_path(game))
    end

    it "sends the player back to play when a question is outstanding" do
      allow(EmpireGateway).to receive(:nation)
        .and_raise(EmpireGateway::AwaitingAnswer, "the session is waiting for an answer")
      sign_in

      get game_nation_path(game)

      expect(response).to redirect_to(game_play_path(game))
      expect(flash[:alert]).to match(/Answer the question/)
    end

    # The play page's sidebar asks for this route inside a Turbo frame, and the
    # play page's own copy of that frame is the "Loading…" placeholder — so a
    # redirect would be followed and would wipe the status the player is
    # looking at. Nothing at all leaves the frame as it was.
    context "when the play page's nation pane is asking" do
      let(:frame) { { "Turbo-Frame" => "nation-pane" } }

      # R-17
      it "says the pane fills once the country leaves sanctuary" do
        allow(EmpireGateway).to receive(:nation)
          .and_raise(EmpireGateway::SanctuaryBlocked, "This country has not broken sanctuary yet.")
        sign_in

        get game_nation_path(game), headers: frame

        expect(response).to have_http_status(:ok)
        frame_element = Nokogiri::HTML5(response.body).at_css("turbo-frame#nation-pane")
        expect(frame_element.text).to include("Nation status appears once you leave sanctuary (break).")
      end

      it "leaves the pane alone rather than redirecting when a question is outstanding" do
        allow(EmpireGateway).to receive(:nation)
          .and_raise(EmpireGateway::AwaitingAnswer, "the session is waiting for an answer")
        sign_in

        get game_nation_path(game), headers: frame

        expect(response).to have_http_status(:no_content)
        expect(response.body).to be_empty
      end

      it "leaves the pane alone when the gateway is not answering" do
        allow(EmpireGateway).to receive(:nation)
          .and_raise(EmpireGateway::Unavailable, "The game server is not responding.")
        sign_in

        get game_nation_path(game), headers: frame

        expect(response).to have_http_status(:no_content)
      end
    end

    # R-17
    it "refuses the 13th request within a minute for the same country" do
      allow(EmpireGateway).to receive(:nation).and_return(nation)
      sign_in

      12.times do
        get game_nation_path(game)
        expect(response).to have_http_status(:ok)
      end
      get game_nation_path(game)

      expect(response).to redirect_to(game_play_path(game))
      expect(flash[:alert]).to include("just refreshed")
    end

    it "404s for a game that does not exist" do
      sign_in

      get game_nation_path("nope")

      expect(response).to have_http_status(:not_found)
    end
  end
end
