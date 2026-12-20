require "rails_helper"

# The rule: player-facing controllers reach the gateway only through the
# signed-in player's own country session, and the deity endpoints refuse
# anyone who is not an admin. The first examples list every controller that
# mentions EmpireGateway, so a new one has to be classified here.
RSpec.describe "Gateway sessions by controller", type: :request do
  # Controllers that read the game through the player's own country session.
  def player_controllers = %w[nations_controller plays_controller maps_controller away_headlines_controller route_previews_controller news_relations_controller distribution_routes_controller]
  # Controllers that look at the session the player's own country already has
  # open, and never open one.
  def open_session_readers = %w[transcripts_controller]
  # Controllers under Admin::BaseController, which answers 404 to non-admins.
  def admin_controllers = %w[admin/games_controller]
  # Controllers that only rescue EmpireGateway::Error; the gateway calls are
  # made by a service, not by the controller.
  def rescue_only_controllers = %w[renames_controller joins_controller]

  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia") }
  let(:gateway_session) { { "id" => "sess-1", "phase" => "playing", "awaiting" => "command" } }

  def sign_in(account)
    post session_path, params: { email_address: account.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  def controller_files
    Rails.root.glob("app/controllers/**/*_controller.rb").select do |path|
      path.read.include?("EmpireGateway")
    end.map { |path| path.relative_path_from(Rails.root.join("app/controllers")).to_s.delete_suffix(".rb") }
  end

  # R-79
  it "classifies every controller that mentions EmpireGateway" do
    known = player_controllers + open_session_readers + admin_controllers + rescue_only_controllers

    expect(controller_files).not_to be_empty
    expect(controller_files - known).to be_empty
    expect(known - controller_files).to be_empty
  end

  # R-79
  it "has player controllers that take their session from the shared country-scoped concern" do
    player_controllers.each do |name|
      klass = name.camelize.constantize
      expect(klass.ancestors).to include(EmpireSessionScoped), "#{name} does not include EmpireSessionScoped"
      expect(klass.ancestors).not_to include(Admin::BaseController)
    end
  end

  # R-79
  it "has player controllers and their shared concern that never name the deity login" do
    sources = (player_controllers + open_session_readers).map { |name| Rails.root.join("app/controllers/#{name}.rb") } +
              [ Rails.root.join("app/controllers/concerns/empire_session_scoped.rb") ]

    sources.each do |path|
      expect(path.read).not_to match(/deity|DEITY_NAME/i), "#{path.basename} refers to the deity"
    end
  end

  # R-79
  it "has readers of an open session that ask the gateway only for the player's own" do
    open_session_readers.each do |name|
      source = Rails.root.join("app/controllers/#{name}.rb").read
      expect(source.scan(/EmpireGateway\.(\w+)/).flatten.uniq).to eq(%w[player_session]), "#{name} makes another gateway call"
    end
  end

  # R-79
  it "has rescue-only controllers that make no gateway calls themselves" do
    rescue_only_controllers.each do |name|
      source = Rails.root.join("app/controllers/#{name}.rb").read
      expect(source.scan(/EmpireGateway\.(\w+)/)).to be_empty, "#{name} calls the gateway directly"
    end
  end

  # R-79
  it "opens the signed-in player's own country session, never a deity session, for every player page" do
    allow(EmpireGateway).to receive(:open_session).and_return(gateway_session)
    allow(EmpireGateway).to receive(:sector_map).and_return([])
    allow(EmpireGateway).to receive(:nation).and_return(
      "country" => { "money" => 1, "tech" => 0.0, "research" => 0.0, "education" => 0.0,
                     "happiness" => 0.0, "btu" => 1, "milreserve" => 0, "login" => 1_787_531_353 },
      "ships" => [], "planes" => [], "land" => [], "nukes" => []
    )
    sign_in(user)

    [ game_play_path(game), game_map_path(game), game_nation_path(game) ].each do |path|
      get path
    end

    expect(EmpireGateway).to have_received(:open_session).exactly(3).times
    expect(EmpireGateway).to have_received(:open_session)
      .with(game: "alpha", country: "Freedonia", password: country.empire_password, journal_after: 0).exactly(3).times
  end

  # R-79
  it "sends a player with no country in the game to the game's page, without opening any session" do
    other = FactoryBot.create(:user)
    allow(EmpireGateway).to receive(:open_session).and_return(gateway_session)
    sign_in(other)

    [ game_play_path(game), game_map_path(game), game_nation_path(game), game_distribution_routes_path(game) ].each do |path|
      get path
      expect(response).to redirect_to(game_path(game))
    end

    expect(EmpireGateway).not_to have_received(:open_session)
  end

  # R-79
  it "refuses the deity nations endpoint to a signed-in non-admin without touching the gateway" do
    allow(EmpireGateway).to receive(:open_session).and_return(gateway_session)
    sign_in(user)

    get nations_admin_game_path(game)

    expect(response).to have_http_status(:not_found)
    expect(EmpireGateway).not_to have_received(:open_session)
  end

  # R-79
  it "refuses the deity nations endpoint to someone who is not signed in" do
    allow(EmpireGateway).to receive(:open_session).and_return(gateway_session)

    get nations_admin_game_path(game)

    expect(EmpireGateway).not_to have_received(:open_session)
    expect(response).not_to have_http_status(:ok)
  end
end
