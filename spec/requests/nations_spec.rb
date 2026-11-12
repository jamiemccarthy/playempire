require "rails_helper"

RSpec.describe "Nations", type: :request do
  include ActiveSupport::Testing::TimeHelpers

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
         "type_flags" => [ "fish", "canal" ], "type_frnge" => 0, "effic" => 100, "mobil" => 50, "name" => "Nellie" }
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

    # R-97
    context "with a military and an economic unit of each kind the map draws" do
      let(:country_name) { "NationKinds" }

      it "marks each unit's row military or economic from its type, with its efficiency" do
        EmpireReplies.use(self, "nations/military_and_economic_units") do |world|
          world.country("NationKinds", "break")
          capital = world.capital("NationKinds")
          # A country sees only the unit types its tech reaches; no plane or
          # land unit type is in reach at a new country's tech of 0.
          world.deity("edit country #{world.number('NationKinds')} T 200")
          # The deity builds ex nihilo at the type's minimum efficiency; `edit`
          # then brings the units already in the sector to 100, so the second
          # type of each kind stays unfinished. Efficiency is `E` for a ship
          # and `e` for a plane or land unit.
          world.deity("build ship #{capital} fb", "edit ship #{capital} E 100", "build ship #{capital} dd")
          world.deity("build plane #{capital} re", "edit plane #{capital} e 100", "build plane #{capital} f1")
          world.deity("build land #{capital} sup", "edit unit #{capital} e 100", "build land #{capital} inf")
        end
        sign_in

        get game_nation_path(game)

        expect(response).to have_http_status(:ok)
        rows = Nokogiri::HTML5(response.body).css("tr[data-unit-kind]").to_h do |row|
          [ row.at_css("td[data-sort-type]").text.split.first,
            [ row["data-unit-kind"], row["data-unit-military"], row["data-unit-effic"].to_i ] ]
        end
        expect(rows).to eq(
          "fb" => [ "ships", "false", 100 ], "dd" => [ "ships", "true", 20 ],
          "re" => [ "planes", "false", 100 ], "f1" => [ "planes", "true", 10 ],
          "sup" => [ "land", "false", 100 ], "inf" => [ "land", "true", 10 ]
        )
      end
    end

    # R-18
    context "with a unit whose type is beyond what the country's tech can see" do
      let(:country_name) { "NationPrize" }

      it "lists the unit by its type number and counts it military" do
        EmpireReplies.use(self, "nations/unit_above_tech") do |world|
          world.country("NationPrize", "break")
          capital = world.capital("NationPrize")
          # A new country's tech of 0 reaches the fishing boat but no plane
          # type; the deity builds the fighter regardless of tech.
          world.deity("build ship #{capital} fb", "build plane #{capital} f1")
        end
        sign_in

        get game_nation_path(game)

        expect(response).to have_http_status(:ok)
        rows = Nokogiri::HTML5(response.body).css("tr[data-unit-kind]").to_h do |row|
          [ row["data-unit-kind"], [ row.at_css("td[data-sort-type]").text, row["data-unit-military"] ] ]
        end
        expect(rows.fetch("ships")).to eq([ "fb   fishing boat", "false" ])
        expect(rows.fetch("planes")).to match([ a_string_matching(/\Aunknown type \d+\z/), "true" ])
      end
    end

    # R-95
    context "with ships in a fleet and out of one, carrying cargo and a plane" do
      let(:country_name) { "NationShipsAboard" }

      it "gives each sector's ships to the map, by fleet, with their own figures, cargo against capacity, orders and the plane aboard" do
        EmpireReplies.use(self, "nations/ships_with_cargo_and_a_plane_aboard") do |world|
          world.country("NationShipsAboard", "break")
          capital = world.capital("NationShipsAboard")
          # Enough tech that the country sees the carrier's and fighter's types.
          world.deity("edit country #{world.number('NationShipsAboard')} T 400")
          # Edit keys for a ship: F fleet, f food, m military, R retreat path,
          # W retreat conditions (1 with the fleet, 2 injured, 4 torpedoed).
          built = world.deity("build ship #{capital} car")
          carrier = built.to_s[/\(#(\d+)\)/, 1] or raise "no ship number in #{built.inspect}"
          # The carrier's tech is well above its type's, so its speed, range
          # and guns are raised from the type's base figures.
          world.deity("edit ship #{carrier} E 100 F a f 30 m 5 R yu W 7 T 600")
          world.deity("build ship #{capital} fb")
          world.deity("build plane #{capital} f1")
          world.deity("edit plane #{capital} s #{carrier}")
        end
        sign_in

        get game_nation_path(game)

        expect(response).to have_http_status(:ok)
        sectors = JSON.parse(Nokogiri::HTML5(response.body).at_css("[data-sector-units]")["data-sector-units"])
        capital = sectors.fetch("0,0")
        expect(capital.fetch("hover")).to eq([ "fleet a: aircraft carrier", "fishing boat" ])
        fleet_a, loose = capital.fetch("groups")
        expect(fleet_a.fetch("title")).to eq("Fleet a")
        carrier = fleet_a.fetch("units").sole
        expect(carrier.fetch("title")).to match(/\A#\d+ aircraft carrier\z/)
        # Spd, Rng and Fir are what `sstat *` printed for these ships in the
        # same recording world: 59, 3 and 2 for the carrier at tech 600, and
        # 10, 0 and 0 for the fishing boat.
        expect(carrier.fetch("stats").map { |label, value, _| [ label, value ] }).to eq([
          [ "Eff", "100%" ], [ "Mob", "0" ], [ "Tech", "600" ], [ "Spd", "59" ], [ "Rng", "3" ], [ "Fir", "2" ],
          [ "Mil", "5/350" ], [ "Shell", "0/500" ], [ "Gun", "0/4" ], [ "Pet", "0/500" ], [ "Food", "30/900" ]
        ])
        expect(carrier.fetch("notes")).to match([
          a_string_matching(/\APlanes aboard: #\d+ Sopwith Camel \(holds 40 planes, 40 helicopters, 10 extra-light planes\)\z/),
          "Retreat: path yu, when injured or torpedoed, with its fleet"
        ])
        expect(loose.fetch("title")).to eq("No fleet")
        expect(loose.fetch("units").sole.fetch("stats").map { |label, value, _| [ label, value ] }).to eq([
          [ "Eff", "20%" ], [ "Mob", "0" ], [ "Tech", "0" ], [ "Spd", "10" ],
          [ "Civ", "0/300" ], [ "Mil", "0/10" ], [ "Food", "0/900" ], [ "Uw", "0/15" ]
        ])
      end
    end

    # R-97
    context "with planes in a wing and out of one, land units in an army and out of one, and a plane aboard a ship" do
      let(:country_name) { "NationWingsArmies" }

      it "lists planes by wing and land units by army, with the plane aboard under its ship" do
        EmpireReplies.use(self, "nations/wings_armies_and_a_plane_aboard") do |world|
          world.country("NationWingsArmies", "break")
          capital = world.capital("NationWingsArmies")
          world.deity("edit country #{world.number('NationWingsArmies')} T 400")
          build = lambda do |what|
            reply = world.deity("build #{what}").to_s
            reply[/#(\d+)/, 1] or raise "no unit number in #{reply}"
          end
          carrier = build.call("ship #{capital} car")
          # Edit keys: w a plane's wing, s the ship it is on; a a land unit's
          # army, F its fortification, Z the efficiency it retreats below, f food.
          2.times { world.deity("edit plane #{build.call("plane #{capital} f1")} w a") }
          build.call("plane #{capital} re")
          world.deity("edit plane #{build.call("plane #{capital} f1")} s #{carrier}")
          world.deity("edit unit #{build.call("land #{capital} inf")} a b F 10 Z 30 f 20")
          world.deity("edit unit #{build.call("land #{capital} inf")} a b")
          build.call("land #{capital} art")
        end
        sign_in

        get game_nation_path(game)

        expect(response).to have_http_status(:ok)
        html = Nokogiri::HTML5(response.body)
        capital = JSON.parse(html.at_css("[data-sector-units]")["data-sector-units"]).fetch("0,0")
        expect(capital.fetch("hover")).to eq([
          "aircraft carrier", "wing a: 2 Sopwith Camels", "recon", "army b: 2 infantry units", "artillery"
        ])
        groups = capital.fetch("groups").to_h { |group| [ group.fetch("title"), group.fetch("units") ] }
        expect(groups.keys).to eq([ "No fleet", "Wing a", "No wing", "Army b", "No army" ])
        expect(groups.fetch("No fleet").sole.fetch("notes").first).to match(/\APlanes aboard: #\d+ Sopwith Camel \(holds/)
        fortified = groups.fetch("Army b").first
        expect(fortified.fetch("stats").map { |label, value, _| [ label, value ] })
          .to include([ "Fort", "10" ], [ "Ret", "30%" ], [ "Food", "20" ])

        wings = html.css("tr[data-unit-kind='planes'] td[data-sort-group]").map(&:text)
        armies = html.css("tr[data-unit-kind='land'] td[data-sort-group]").map(&:text)
        expect(wings).to contain_exactly("a", "a", "", "")
        expect(armies).to contain_exactly("b", "b", "")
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

      # R-134
      it "answers a refresh past its rate limit with 429 and how long to wait" do
        allow(EmpireGateway).to receive(:nation).and_return(nation)
        sign_in

        freeze_time do
          12.times { get game_nation_path(game), headers: frame }
          expect(response).to have_http_status(:ok)
          get game_nation_path(game), headers: frame
        end

        expect(response).to have_http_status(:too_many_requests)
        expect(response.headers["Retry-After"]).to eq(PaneRateLimit::RETRY_AFTER.to_i.to_s)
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
