require "rails_helper"

RSpec.describe "Nations", type: :request do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  # Each recorded example names its own country, so it gets a fresh capital in
  # the recording world (the empire-server skill, testing-with-recorded-replies.md).
  let(:country_name) { "Freedonia" }
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 1, name: country_name) }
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
    context "after the country has left sanctuary" do
      let(:country_name) { "NationBroken" }

      it "opens the country's own session and renders the summary and roster" do
        EmpireReplies.use(self, "nations/after_break") { |world| world.country("NationBroken", "break") }
        sign_in

        get game_nation_path(game)

        expect(response).to have_http_status(:ok)
        stats = Nokogiri::HTML5(response.body).css(".pe-nation__stat").to_h { |stat| [ stat.at_css("dt").text, stat.at_css("dd").text ] }
        # Empire starts a country with money, and none of the rest yet.
        expect(stats["Money"]).to match(/\A\d{1,3}(,\d{3})*\z/)
        expect(stats["Money"].delete(",").to_i).to be > 0
        # A new country starts with no units of any kind.
        expect(response.body).to include("No ships built yet").and include("No planes built yet")
      end
    end

    # R-127
    context "with one ship in a fleet and one in none" do
      let(:country_name) { "NationFleets" }

      it "gives each ship's number and fleet letter, leaving the fleet empty for a ship in no fleet" do
        EmpireReplies.use(self, "nations/ships_in_and_out_of_a_fleet") do |world|
          world.country("NationFleets", "break")
          # The deity builds ex nihilo, in any sector, for the sector's owner.
          capital = world.capital("NationFleets")
          world.deity("build ship #{capital} fb")
          world.country("NationFleets", "fleetadd a *")
          world.deity("build ship #{capital} fb")
        end
        sign_in

        get game_nation_path(game)

        expect(response).to have_http_status(:ok)
        table = Nokogiri::HTML5(response.body).css(".pe-nation__roster").find { |section| section.at_css("h2").text == "Ships" }
        headings = table.css("thead th").map { |th| th.text.strip }
        expect(headings).to eq([ "No.", "Name", "Type", "Fleet", "Location", "Efficiency", "Mobility" ])

        rows = table.css("tbody tr").map { |tr| tr.css("td").map { |td| td.text.strip } }
        expect(rows.size).to eq(2)
        expect(rows.map(&:first)).to all(match(/\A\d+\z/))
        expect(rows.map(&:first).uniq.size).to eq(2)
        expect(rows.map { |row| row[3] }).to contain_exactly("a", "")
      end
    end

    it "lists the country's ships by name" do
      allow(EmpireGateway).to receive(:nation).and_return(nation)
      sign_in

      get game_nation_path(game)

      expect(response.body).to include("Nellie")
    end

    it "leaves BTUs to the readout beside the command field" do
      allow(EmpireGateway).to receive(:nation).and_return(nation)
      sign_in

      get game_nation_path(game)

      expect(response.body).not_to include("BTU")
    end

    # R-17
    context "in sanctuary" do
      let(:country_name) { "NationSanctuary" }

      it "sends the player back to play with guidance when sanctuary blocks the nation page" do
        EmpireReplies.use(self, "nations/in_sanctuary")
        sign_in

        get game_nation_path(game)

        expect(response).to redirect_to(game_play_path(game))
        expect(flash[:alert]).to match(/break/i)
      end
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
      context "in sanctuary" do
        let(:country_name) { "NationPaneSanctuary" }

        it "says the pane fills once the country leaves sanctuary" do
          EmpireReplies.use(self, "nations/pane_in_sanctuary")
          sign_in

          get game_nation_path(game), headers: frame

          expect(response).to have_http_status(:ok)
          frame_element = Nokogiri::HTML5(response.body).at_css("turbo-frame#nation-pane")
          expect(frame_element.text).to include("Nation status appears once you leave sanctuary (break).")
        end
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
