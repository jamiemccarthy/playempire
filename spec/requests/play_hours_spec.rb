require "rails_helper"

# R-167
RSpec.describe "A game outside its hours of play", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { FactoryBot.create(:user) }
  let(:game) do
    FactoryBot.create(:game, name: "alpha", status: "running", set_up_at: 1.day.ago,
                      settings: { "opens_utc_hour" => 13, "closes_utc_hour" => 3 })
  end
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia") }
  let(:awaiting) { "command" }

  before do
    allow(EmpireGateway).to receive(:open_session).and_return(
      { "id" => "sess-1", "phase" => "playing", "awaiting" => awaiting, "question" => "Number? " }
    )
    allow(EmpireGateway).to receive(:send_line)
    allow(EmpireGateway).to receive(:run_command)
    allow(EmpireOutputBroadcast).to receive(:deliver)
  end

  # Signed in at that time too, so the session is a fresh one.
  def at(hour, minute = 0, second = 0)
    travel_to(Time.utc(2027, 1, 5, hour, minute, second)) do
      post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
      yield
    end
  end

  def send_command(line) = post(game_play_input_path(game), params: { command: { line: line } }, as: :turbo_stream)

  it "sends a command while the game is open, from opening time until the moment it closes" do
    at(13) { send_command("census *") }
    at(2, 59, 59) { send_command("census *") }

    expect(EmpireGateway).to have_received(:send_line).twice
  end

  it "refuses every command from closing time on, even one that only reads, and says when it opens" do
    at(3) { send_command("census *") }
    at(12, 59, 59) { send_command("version") }

    expect(EmpireGateway).not_to have_received(:send_line)
    expect(EmpireOutputBroadcast).to have_received(:deliver).twice.with(
      game: "alpha", country: "Freedonia",
      payload: { kind: "refused", text: "The game is closed until 13:00 UTC, so that wasn't sent." }
    )
  end

  context "when a question is open" do
    let(:awaiting) { "argument" }

    it "refuses the answer too" do
      at(4) { send_command("5") }

      expect(EmpireGateway).not_to have_received(:send_line)
    end
  end

  it "runs no route preview" do
    at(4) do
      post game_route_preview_path(game), params: { from_x: 0, from_y: 0, to_x: 2, to_y: 0 }, as: :json
    end

    expect(response.parsed_body).to eq("path" => nil)
    expect(EmpireGateway).not_to have_received(:run_command)
  end

  it "refuses to rename the country" do
    Flipper.enable(:f202608_country_rename)
    allow(CountryRename).to receive(:new)

    at(4) { post game_rename_path(game), params: { country: { name: "Sylvania" } } }

    expect(response).to redirect_to(game_play_path(game))
    expect(CountryRename).not_to have_received(:new)
  end

  it "still shows the play page with its scrollback, and reads the map pane" do
    Scrollback.create!(country: country, recent: "Your sectors are fine.\n")
    allow(EmpireGateway).to receive(:sector_map).and_return([])

    at(4) do
      get game_play_path(game)
      page = Nokogiri::HTML(response.body)
      expect(page.at_css("#empire-transcript").text).to include("Your sectors are fine.")
      expect(page.at_css(".pe-play-closed")["hidden"]).to be_nil
      expect(page.at_css(".pe-play-closed").text).to include("closed until 13:00 UTC")
      expect(page.at_css(".pe-command input[type=submit]")["disabled"]).to be_present

      get game_map_path(game), headers: { "Turbo-Frame" => "map-pane" }
      expect(response).to have_http_status(:ok)
      expect(EmpireGateway).to have_received(:sector_map)
    end
  end

  it "shows the page ready for commands while the game is open" do
    at(14) { get game_play_path(game) }
    page = Nokogiri::HTML(response.body)

    expect(page.at_css(".pe-play-closed")["hidden"]).to be_present
    expect(page.at_css(".pe-command input[type=submit]")["disabled"]).to be_nil
  end

  it "says the hours on the game's page, the games list and the play page, and only for a game that has them" do
    at(14) do
      [ game_path(game), games_path, game_play_path(game) ].each do |path|
        get path
        expect(response.body).to include("13:00 to 03:00 UTC")
      end

      game.update!(settings: {})
      [ game_path(game), games_path, game_play_path(game) ].each do |path|
        get path
        expect(response.body).not_to include("local-hours")
        expect(response.body).not_to include("pe-play-closed")
      end
    end
  end
end
