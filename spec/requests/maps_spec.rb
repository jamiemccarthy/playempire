require "rails_helper"

RSpec.describe "Maps", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  # Each recorded example names its own country, so it gets a fresh capital in
  # the recording world (the empire-server skill, testing-with-recorded-replies.md).
  let(:country_name) { "Freedonia" }
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 1, name: country_name) }
  let(:session) { { "id" => "sess-1", "phase" => "playing", "awaiting" => "command" } }

  def sign_in
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  before do
    ActionController::Base.cache_store.clear
    allow(EmpireGateway).to receive(:open_session).and_return(session)
  end

  describe "GET the map page" do
    it "sends someone who is not signed in to sign in" do
      get game_map_path(game)

      expect(response).to redirect_to(new_session_path)
    end

    # R-79
    context "after the country has left sanctuary" do
      let(:country_name) { "MapBroken" }

      it "opens the country's own session and renders the composited cells" do
        EmpireReplies.use(self, "maps/after_break") { |world| world.country("MapBroken", "break") }
        sign_in

        get game_map_path(game)

        expect(response).to have_http_status(:ok)
        page = Nokogiri::HTML5(response.body)
        # Leaving sanctuary leaves the capital at 0,0, and the land around it in sight.
        expect(page.at_css("td[data-x='0'][data-y='0']").text.strip).to eq("c")
        expect(page.css("td.pe-map__cell").size).to be > 2
      end
    end

    it "shows a message rather than an empty table when nothing has been seen" do
      allow(EmpireGateway).to receive(:sector_map).and_return([])
      sign_in

      get game_map_path(game)

      expect(response.body).to include("Nothing sighted or remembered yet")
    end

    # R-17
    context "in sanctuary" do
      let(:country_name) { "MapSanctuary" }

      it "sends the player back to play with guidance when sanctuary blocks the map" do
        EmpireReplies.use(self, "maps/in_sanctuary")
        sign_in

        get game_map_path(game)

        expect(response).to redirect_to(game_play_path(game))
        expect(flash[:alert]).to match(/break/i)
      end
    end

    it "tells the player when the gateway is not answering" do
      allow(EmpireGateway).to receive(:sector_map)
        .and_raise(EmpireGateway::Unavailable, "The game server is not responding.")
      sign_in

      get game_map_path(game)

      expect(response).to redirect_to(game_play_path(game))
      expect(flash[:alert]).to match(/not responding/)
    end

    it "sends a player with no country in that game to the game's page" do
      other = FactoryBot.create(:user)
      post session_path, params: { email_address: other.email_address, password: "passwordnjR5ywKTD9IX" }

      get game_map_path(game)

      expect(response).to redirect_to(game_path(game))
    end

    it "sends the player back to play when a question is outstanding" do
      allow(EmpireGateway).to receive(:sector_map)
        .and_raise(EmpireGateway::AwaitingAnswer, "the session is waiting for an answer")
      sign_in

      get game_map_path(game)

      expect(response).to redirect_to(game_play_path(game))
      expect(flash[:alert]).to match(/Answer the question/)
    end

    # The play page's map pane asks for this route inside a Turbo frame, and
    # the play page's own copy of that frame is the "Loading…" placeholder —
    # so a redirect would be followed and would wipe the map the player is
    # looking at. Nothing at all leaves the frame as it was.
    context "when the play page's map pane is asking" do
      let(:frame) { { "Turbo-Frame" => "map-pane" } }

      # R-17
      context "in sanctuary" do
        let(:country_name) { "MapPaneSanctuary" }

        it "says the pane fills once the country leaves sanctuary" do
          EmpireReplies.use(self, "maps/pane_in_sanctuary")
          sign_in

          get game_map_path(game), headers: frame

          expect(response).to have_http_status(:ok)
          frame_element = Nokogiri::HTML5(response.body).at_css("turbo-frame#map-pane")
          expect(frame_element.text).to include("The map appears once you leave sanctuary (break).")
        end
      end

      it "leaves the pane alone rather than redirecting when a question is outstanding" do
        allow(EmpireGateway).to receive(:sector_map)
          .and_raise(EmpireGateway::AwaitingAnswer, "the session is waiting for an answer")
        sign_in

        get game_map_path(game), headers: frame

        expect(response).to have_http_status(:no_content)
        expect(response.body).to be_empty
      end

      it "leaves the pane alone when the gateway is not answering" do
        allow(EmpireGateway).to receive(:sector_map)
          .and_raise(EmpireGateway::Unavailable, "The game server is not responding.")
        sign_in

        get game_map_path(game), headers: frame

        expect(response).to have_http_status(:no_content)
      end

      # R-134
      it "answers a refresh past its rate limit with 429 and how long to wait" do
        allow(EmpireGateway).to receive(:sector_map).and_return([])
        sign_in

        freeze_time do
          12.times { get game_map_path(game), headers: frame }
          expect(response).to have_http_status(:ok)
          get game_map_path(game), headers: frame
        end

        expect(response).to have_http_status(:too_many_requests)
        expect(response.headers["Retry-After"]).to eq(PaneRateLimit::RETRY_AFTER.to_i.to_s)
        expect(response.body).to be_empty
      end
    end

    # R-17
    it "refuses the 13th request within a minute for the same country" do
      allow(EmpireGateway).to receive(:sector_map).and_return([])
      sign_in

      12.times do
        get game_map_path(game)
        expect(response).to have_http_status(:ok)
      end
      get game_map_path(game)

      expect(response).to redirect_to(game_play_path(game))
      expect(flash[:alert]).to include("map was just refreshed")
    end

    it "404s for a game that does not exist" do
      sign_in

      get game_map_path("nope")

      expect(response).to have_http_status(:not_found)
    end
  end
end
