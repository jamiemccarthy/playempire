require "rails_helper"

RSpec.describe "Admin", type: :request do
  let(:admin) { FactoryBot.create(:user, :admin) }
  let(:non_admin) { FactoryBot.create(:user) }

  # The dashboard checks Docker and the gateway (AdminAnomalies); both are up
  # here, and the game page finds no container.
  before do
    allow(ContainerManager).to receive(:new)
      .and_return(instance_double(ContainerManager, availability: :available, status_for: nil, list: []))
    allow(EmpireGateway).to receive(:up?).and_return(true)
  end

  def sign_in_as(user)
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  # R-55
  describe "access control" do
    it "lets an admin reach /admin" do
      sign_in_as(admin)
      get admin_root_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Admin")
    end

    it "returns 404 for a signed-in non-admin" do
      sign_in_as(non_admin)
      get admin_root_path

      expect(response).to have_http_status(:not_found)
    end

    it "redirects to sign in for an unauthenticated visitor" do
      get admin_root_path

      expect(response).to redirect_to(new_session_path)
    end

    # Both sign in first: the sign-in page is behind the launch gate too.
    it "returns 404 for every page to a non-admin while the launch flag is off" do
      sign_in_as(non_admin)
      Flipper.disable(:f202608_launched)

      [ admin_root_path, games_path ].each do |path|
        get path
        expect(response).to have_http_status(:not_found), path
      end
    end

    it "lets an admin reach every page while the launch flag is off" do
      sign_in_as(admin)
      Flipper.disable(:f202608_launched)

      [ admin_root_path, games_path ].each do |path|
        get path
        expect(response).to have_http_status(:ok), path
      end
    end
  end

  describe "admin games index" do
    it "lists games" do
      FactoryBot.create(:game, name: "alpha")
      sign_in_as(admin)

      get admin_games_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("alpha")
    end

    it "returns 404 for a non-admin" do
      sign_in_as(non_admin)

      get admin_games_path

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "new game form" do
    it "shows the form to an admin" do
      sign_in_as(admin)

      get new_admin_game_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("New game")
    end

    it "returns 404 for a non-admin" do
      sign_in_as(non_admin)

      get new_admin_game_path

      expect(response).to have_http_status(:not_found)
    end
  end

  # R-19
  describe "create game" do
    it "passes the form's maximum BTUs to the game options" do
      sign_in_as(admin)
      orchestrator = instance_double(GameOrchestrator, call: nil)
      received = nil
      allow(GameOrchestrator).to receive(:new) { |options| received = options; orchestrator }

      post admin_games_path, params: { game: {
        name: "alpha", num_countries: 4, world_x: 64, world_y: 32, sectors_per_country: 34,
      mountain_percent: 10, coast_percent: 10, islands_per_country: 2, island_size: 2,
        etu_per_update: 60, max_btus: 1200, update_minutes: 10, blitz: "0",
        reminder_offset_minutes: 1440
      } }

      expect(response).to redirect_to(admin_game_path("alpha"))
      expect(received.max_btus).to eq(1200)
    end

    it "refuses an odd world size, creating nothing" do
      sign_in_as(admin)

      expect {
        post admin_games_path, params: { game: {
          name: "alpha", num_countries: 4, world_x: 65, world_y: 32, sectors_per_country: 34,
      mountain_percent: 10, coast_percent: 10, islands_per_country: 2, island_size: 2,
          etu_per_update: 60, max_btus: 640, update_minutes: 10, blitz: "0",
          reminder_offset_minutes: 1440
        } }
      }.not_to change(Game, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("World width must be an even number (got 65)")
    end
  end

  # R-77
  describe "finish game" do
    let(:game) { FactoryBot.create(:game, name: "alpha", status: "running", ending_rule: "admin_declared") }

    before do
      allow(EmpireGateway).to receive(:open_session).and_raise(EmpireGateway::Unavailable, "down")
    end

    it "finishes a running game with the admin's reason and identity" do
      sign_in_as(admin)

      post finish_admin_game_path(game), params: { finish: { reason: "Players agreed to stop" } }

      expect(response).to redirect_to(admin_game_path("alpha"))
      game.reload
      expect(game).to be_finished
      expect(game.ending_reason).to eq("Players agreed to stop")
      expect(game.finished_by).to eq(admin)
    end

    it "refuses without a reason" do
      sign_in_as(admin)

      post finish_admin_game_path(game), params: { finish: { reason: "  " } }

      expect(game.reload).to be_running
      expect(flash[:alert]).to include("reason")
    end

    it "offers the form on a running game's page" do
      sign_in_as(admin)
      allow(ContainerManager).to receive(:new).and_return(instance_double(ContainerManager, availability: :service_unreachable))

      get admin_game_path(game)

      expect(response.body).to include(finish_admin_game_path(game))
    end

    it "returns 404 for a non-admin and finishes nothing" do
      sign_in_as(non_admin)

      post finish_admin_game_path(game), params: { finish: { reason: "mine now" } }

      expect(response).to have_http_status(:not_found)
      expect(game.reload).to be_running
    end
  end

  describe "show game" do
    it "shows game details, including when it started and last ran a command" do
      game = FactoryBot.create(:game, name: "alpha", status: "running",
                                set_up_at: Time.utc(2026, 9, 20, 8, 0, 0),
                                container_name: "playempire-game-1")
      country = FactoryBot.create(:country, game: game, number: 1, name: "Freedonia")
      Command.create!(game: game, country: country, sequence: 1,
                      issued_at: Time.utc(2026, 9, 20, 9, 0, 0),
                      command: "move c", kind: :command, output: Command.gzip("[]"))
      sign_in_as(admin)

      get admin_game_path(game)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("alpha")
      expect(response.body).to include("Started running")
      expect(response.body).to include("2026-09-20T08:00:00Z")
      expect(response.body).to include("Last human command")
      expect(response.body).to include("2026-09-20T09:00:00Z")
    end

    it "returns 404 for a non-admin" do
      game = FactoryBot.create(:game, name: "alpha")
      sign_in_as(non_admin)

      get admin_game_path(game)

      expect(response).to have_http_status(:not_found)
    end
  end

  # R-82
  describe "anomalies on the dashboard" do
    it "lists each finding, linked to its game" do
      FactoryBot.create(:game, name: "stuck", deity_locked_until: 2.minutes.ago, deity_lock_token: "t")
      sign_in_as(admin)

      get admin_root_path

      expect(response.body).to include("Anomalies")
      expect(response.body).to include(%(href="#{admin_game_path("stuck")}"))
      expect(response.body).to include("deity session lock was never released")
    end

    it "labels a finding about the whole site rather than a game" do
      allow(EmpireGateway).to receive(:up?).and_return(false)
      sign_in_as(admin)

      get admin_root_path

      expect(response.body).to include("Site")
      expect(response.body).to include("the gateway is unreachable")
    end

    it "says when there is nothing to report" do
      sign_in_as(admin)

      get admin_root_path

      expect(response.body).to include("Nothing odd found.")
    end
  end

  # R-83
  describe "players active this week on the dashboard" do
    it "lists each with when they were last active and the countries they hold" do
      player = FactoryBot.create(:user, email_address: "recent@example.com")
      player.sessions.create!(last_used_at: 2.hours.ago)
      FactoryBot.create(:country, game: FactoryBot.create(:game, name: "alpha"), user: player, name: "Freedonia")
      gone = FactoryBot.create(:user, email_address: "gone@example.com")
      gone.sessions.create!(last_used_at: 8.days.ago)
      sign_in_as(admin)

      get admin_root_path

      expect(response.body).to include("recent@example.com")
      expect(response.body).to include("Freedonia (alpha)")
      expect(response.body).to include("about 2 hours ago")
      expect(response.body).not_to include("gone@example.com")
    end
  end

  # R-84
  describe "each game's people on the dashboard" do
    it "shows who plays a game and who is signed up but holds no country" do
      game = FactoryBot.create(:game, name: "alpha", status: "running")
      FactoryBot.create(:country, game: game, name: "Freedonia",
                                  user: FactoryBot.create(:user, email_address: "player@example.com"))
      FactoryBot.create(:game_reservation, game: game, country_name: "Sylvania",
                                           user: FactoryBot.create(:user, email_address: "waiting@example.com"))
      sign_in_as(admin)

      get admin_root_path

      expect(response.body).to include("Playing: Freedonia (player@example.com)")
      expect(response.body).to include("Signed up: Sylvania (waiting@example.com)")
    end

    it "makes the same number of queries however many games are listed" do
      sign_in_as(admin)
      add_game = lambda do |n|
        game = FactoryBot.create(:game, name: "listed-#{n}", status: "running")
        FactoryBot.create(:country, game: game, user: FactoryBot.create(:user))
        FactoryBot.create(:game_reservation, game: game)
      end
      count_queries = lambda do
        count = 0
        counter = ->(*, payload) { count += 1 unless payload[:name] == "SCHEMA" || payload[:cached] }
        ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { get admin_root_path }
        count
      end

      add_game.call(1)
      with_one = count_queries.call
      add_game.call(2)
      add_game.call(3)

      expect(count_queries.call).to eq(with_one)
    end
  end

  describe "destroy game" do
    it "returns 404 for a non-admin" do
      game = FactoryBot.create(:game, name: "alpha")
      sign_in_as(non_admin)

      delete admin_game_path(game)

      expect(response).to have_http_status(:not_found)
    end
  end

  # R-55
  describe "mission_control-jobs" do
    it "is reachable for an admin" do
      sign_in_as(admin)

      get "/admin/jobs"

      expect(response).to have_http_status(:ok)
    end

    it "returns 404 for a non-admin" do
      sign_in_as(non_admin)

      get "/admin/jobs"

      expect(response).to have_http_status(:not_found)
    end

    it "redirects to sign in for an unauthenticated visitor" do
      get "/admin/jobs"

      expect(response).to redirect_to(%r{/session/new\z})
    end
  end
end
