require "rails_helper"

# R-56
RSpec.describe "Admin game actions", type: :request do
  let(:admin) { FactoryBot.create(:user, :admin) }
  let(:container_manager) { instance_double(ContainerManager) }

  def sign_in_as(user)
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  def valid_game_params(overrides = {})
    { name: "alpha", num_countries: 4, world_x: 64, world_y: 32, sectors_per_country: 34,
      mountain_percent: 10, coast_percent: 10, islands_per_country: 2, island_size: 2,
      etu_per_update: 60, max_btus: 1200, update_minutes: 10, blitz: "0",
      reminder_offset_minutes: 1440 }.merge(overrides)
  end

  before do
    sign_in_as(admin)
    allow(ContainerManager).to receive(:new).and_return(container_manager)
  end

  describe "create" do
    it "re-renders the form with the error and creates no game when an option is invalid" do
      expect(GameOrchestrator).not_to receive(:new)

      expect {
        post admin_games_path, params: { game: valid_game_params(name: "Bad Name!") }
      }.not_to change(Game, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("name must match")
    end

    it "shows a GameOrchestrator::Error the same way" do
      orchestrator = instance_double(GameOrchestrator)
      allow(orchestrator).to receive(:call).and_raise(GameOrchestrator::Error, "game 'alpha' already exists")
      allow(GameOrchestrator).to receive(:new).and_return(orchestrator)

      expect {
        post admin_games_path, params: { game: valid_game_params }
      }.not_to change(Game, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("game &#39;alpha&#39; already exists")
    end
  end

  # Through the form to the container: the game row, and the econfig and
  # environment GameProvisionJob gives the game's container.
  describe "whether the game uses food" do
    include ActiveJob::TestHelper

    newcap_script = <<~SCRIPT
      add 1 1 1 p
      newcap 1 10,4
      add 2 2 2 p
      newcap 2 -20,8
      add 3 3 3 p
      newcap 3 30,-6
      add 4 4 4 p
      newcap 4 -30,-6
      add 5 visitor visitor v
    SCRIPT

    before do
      allow(container_manager).to receive_messages(status_for: nil, write_config: nil, create_world: nil,
                                                   create: "container-abc", start: nil,
                                                   logs: "Listening on 0.0.0.0\n", read_newcap_script: newcap_script)
    end

    def create_game(name, params)
      perform_enqueued_jobs(only: GameProvisionJob) do
        post admin_games_path, params: { game: valid_game_params(name: name, **params) }
      end
      Game.find_by!(name: name)
    end

    it "creates a game that uses food when the box is ticked" do
      game = create_game("hungry", uses_food: "1")

      expect(game.settings).to include("uses_food" => true)
      expect(game).to be_uses_food
      expect(container_manager).to have_received(:write_config)
        .with(game.container_name, hash_including("econfig" => a_string_matching(/^NOFOOD 0$/)))
      expect(container_manager).to have_received(:create)
        .with(game_id: game.id, env: hash_including("EMPIRE_NOFOOD" => "0"))
    end

    it "creates a game that doesn't use food when the box is left alone" do
      game = create_game("well-fed", {})

      expect(game.settings).to include("uses_food" => false)
      expect(game).not_to be_uses_food
      expect(container_manager).to have_received(:write_config)
        .with(game.container_name, hash_including("econfig" => a_string_matching(/^NOFOOD 1$/)))
      expect(container_manager).to have_received(:create)
        .with(game_id: game.id, env: hash_including("EMPIRE_NOFOOD" => "1"))
    end
  end

  describe "start and stop" do
    let(:game) { FactoryBot.create(:game, name: "alpha", status: "running", container_name: "playempire-game-1") }

    it "starts the game's container and redirects to the game" do
      allow(container_manager).to receive(:start)
      game.update!(status: "stopped", status_before_stop: "running")

      post start_admin_game_path(game)

      expect(container_manager).to have_received(:start).with(container_id: "playempire-game-1")
      expect(game.reload.status).to eq("running")
      expect(response).to redirect_to(admin_game_path("alpha"))
      expect(flash[:notice]).to eq("Container started.")
    end

    it "stops the game's container and redirects to the game" do
      allow(container_manager).to receive(:stop)

      post stop_admin_game_path(game)

      expect(container_manager).to have_received(:stop).with(container_id: "playempire-game-1")
      expect(game.reload.status).to eq("stopped")
      expect(response).to redirect_to(admin_game_path("alpha"))
      expect(flash[:notice]).to eq("Container stopped.")
    end

    it "redirects with the error when the container manager fails" do
      allow(container_manager).to receive(:start).and_raise(ContainerManager::Error, "no such container")

      post start_admin_game_path(game)

      expect(response).to redirect_to(admin_game_path("alpha"))
      expect(flash[:alert]).to eq("no such container")
    end
  end

  describe "destroy" do
    it "removes the row, then leaves the container, its volumes and its archives to jobs" do
      game = FactoryBot.create(:game, name: "alpha", container_name: "playempire-game-1")
      allow(container_manager).to receive(:destroy)

      expect {
        delete admin_game_path(game), params: { confirm_name: "alpha" }
      }.to change(Game, :count).by(-1)
        .and have_enqueued_job(GameContainerRemovalJob).with("playempire-game-1")
        .and have_enqueued_job(GameBackupRemovalJob).with(game.id)

      expect(container_manager).not_to have_received(:destroy)
      expect(response).to redirect_to(admin_games_path)
      expect(response).to have_http_status(:see_other)
    end

    it "refuses without the game's name typed to confirm" do
      game = FactoryBot.create(:game, name: "alpha", container_name: "playempire-game-1")

      [ {}, { confirm_name: "" }, { confirm_name: "Alpha" } ].each do |params|
        expect {
          delete admin_game_path(game), params: params
        }.not_to change(Game, :count)
        expect(response).to redirect_to(admin_game_path("alpha"))
        expect(flash[:alert]).to eq("Type the game's name to destroy it.")
      end
      expect(GameContainerRemovalJob).not_to have_been_enqueued
      expect(GameBackupRemovalJob).not_to have_been_enqueued
    end

    it "queues no container removal for a game that has no container yet" do
      game = FactoryBot.create(:game, name: "alpha", container_name: nil)

      expect {
        delete admin_game_path(game), params: { confirm_name: "alpha" }
      }.to change(Game, :count).by(-1)

      expect(GameContainerRemovalJob).not_to have_been_enqueued
    end

    it "offers the destroy form on the game's page, behind the typed name" do
      game = FactoryBot.create(:game, name: "alpha", container_name: nil)
      allow(container_manager).to receive(:availability).and_return(:service_unreachable)

      get admin_game_path(game)

      expect(response.body).to include("Type alpha to confirm")
      expect(response.body).to include('data-confirm-name-name-value="alpha"')
      expect(Capybara.string(response.body).find(".pe-admin-danger")).to have_text("purge the cache for assets.playempire.net", normalize_ws: true)
    end
  end

  describe "the game's clock" do
    it "shows a running game's turn and next update, as Empire last reported them" do
      game = FactoryBot.create(:game, name: "alpha", status: "running", container_name: nil,
                                      turn: 12, next_update_at: Time.utc(2026, 10, 29, 22, 10))
      allow(container_manager).to receive(:availability).and_return(:service_unreachable)

      get admin_game_path(game)

      detail = Nokogiri::HTML5(response.body).at_css("dl.pe-admin-detail")
      expect(detail.at_xpath(".//dt[.='Turn']/following-sibling::dd[1]").text).to eq("12")
      expect(detail.at_xpath(".//dt[.='Next update']/following-sibling::dd[1]/time")["datetime"])
        .to eq("2026-10-29T22:10:00Z")
    end

    it "says so when the clock has not been read yet" do
      game = FactoryBot.create(:game, name: "alpha", status: "running", container_name: nil, turn: nil, next_update_at: nil)
      allow(container_manager).to receive(:availability).and_return(:service_unreachable)

      get admin_game_path(game)

      detail = Nokogiri::HTML5(response.body).at_css("dl.pe-admin-detail")
      expect(detail.at_xpath(".//dt[.='Turn']/following-sibling::dd[1]").text).to eq("not read yet")
      expect(detail.at_xpath(".//dt[.='Next update']/following-sibling::dd[1]").text).to eq("not read yet")
    end
  end

  describe "nations" do
    it "renders the nation table without a password column or value, and never dumps raw nat" do
      game = FactoryBot.create(:game, name: "alpha")
      allow(EmpireGateway).to receive(:open_session).and_return({ "id" => "s1" })
      allow(EmpireGateway).to receive(:close_session)
      allow(EmpireGateway).to receive(:run_command)
      allow(EmpireGateway).to receive(:nations).and_return({ "nations" => [
        { "cnum" => 1, "cname" => "Freedonia", "stat" => "ACTIVE", "xcap" => 2, "ycap" => 0,
          "btu" => 255, "money" => 5000, "tech" => 10 }
      ] })

      get nations_admin_game_path(game)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Freedonia")
      expect(response.body).not_to match(/passwd|password/i)
      expect(EmpireGateway).not_to have_received(:run_command)
      expect(EmpireGateway).to have_received(:close_session).with(game: "alpha", session_id: "s1")
    end

    # Empire's real nation table carries every country's password; the page
    # has to show the countries and none of that.
    it "shows Empire's real nation table without any country's password" do
      game = FactoryBot.create(:game, name: "alpha")
      EmpireReplies.use(self, "admin_games/nations") { |world| world.country("AdminListed") }

      get nations_admin_game_path(game)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("AdminListed").and include("POGO")
      expect(response.body).not_to match(/passwd|password/i)
    end
  end

  describe "schedule edit" do
    it "shows the schedule the game's config volume holds" do
      game = FactoryBot.create(:game, name: "alpha", container_name: "playempire-game-1")
      allow(container_manager).to receive(:read_config).with("playempire-game-1", "schedule")
        .and_return("every 37 minutes\n")

      get schedule_admin_game_path(game)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("every 37 minutes")
    end

    it "writes the schedule file, then sends reload and reads the clock on one deity session, then closes it" do
      game = FactoryBot.create(:game, name: "alpha", container_name: "playempire-game-1")
      calls = []
      allow(container_manager).to receive(:write_config) do |name, files|
        calls << [ :write, name, files ]
      end
      allow(EmpireGateway).to receive(:open_session) do |**kwargs|
        calls << [ :open_session, kwargs[:country], kwargs[:deity] ]
        { "id" => "s1" }
      end
      allow(EmpireGateway).to receive(:run_command) do |**kwargs|
        calls << [ :run_command, kwargs[:line] ]
        { "lines" => [] }
      end
      allow(EmpireGateway).to receive(:close_session) { calls << [ :close_session ] }

      patch schedule_admin_game_path(game), params: { game: { schedule_content: "every 10 minutes\n" } }

      expect(response).to have_http_status(:ok)
      expect(game.game_config.schedule).to eq("every 10 minutes\n")
      expect(calls).to eq([
        [ :write, "playempire-game-1", { "schedule" => "every 10 minutes\n" } ],
        [ :open_session, Game::DEITY_NAME, true ],
        [ :run_command, "reload" ],
        [ :run_command, "xdump updates *" ],
        [ :run_command, "xdump game *" ],
        [ :run_command, "xdump updates *" ],
        [ :close_session ]
      ])
    end

    it "moves a running game's clock to the new next update at once, and tells every play page" do
      game = FactoryBot.create(:game, name: "alpha", container_name: "playempire-game-1", turn: 2,
                                      next_update_at: Time.utc(2026, 11, 12, 2, 0))
      FactoryBot.create(:country, game: game, name: "Freedonia")
      next_update = Time.utc(2026, 11, 10, 23, 0)
      replies = {
        "reload" => { "lines" => [] },
        "xdump game *" => { "lines" => [ { "runs" => [ { "text" => "0 0 2 30 1789000000" } ] } ] },
        "xdump updates *" => { "lines" => [
          { "runs" => [ { "text" => "XDUMP updates 1789000000" } ] },
          { "runs" => [ { "text" => next_update.to_i.to_s } ] },
          { "runs" => [ { "text" => "/1" } ] }
        ] }
      }
      allow(container_manager).to receive(:write_config)
      allow(EmpireGateway).to receive_messages(open_session: { "id" => "s1" }, close_session: nil)
      allow(EmpireGateway).to receive(:run_command) { |**kwargs| replies.fetch(kwargs[:line]) }
      allow(EmpireOutputBroadcast).to receive(:clock)

      patch schedule_admin_game_path(game), params: { game: { schedule_content: "2026-11-10 20:00\nevery 60 minutes\n" } }

      expect(response).to have_http_status(:ok)
      expect(game.reload.next_update_at).to eq(next_update)
      expect(EmpireOutputBroadcast).to have_received(:clock).with(game: "alpha", country: "Freedonia")
    end

    it "still reports the schedule saved and reloaded when reading the clock fails" do
      game = FactoryBot.create(:game, name: "alpha", container_name: "playempire-game-1",
                                      next_update_at: Time.utc(2026, 11, 12, 2, 0))
      allow(container_manager).to receive(:write_config)
      allow(EmpireGateway).to receive_messages(open_session: { "id" => "s1" }, close_session: nil)
      allow(EmpireGateway).to receive(:run_command) do |**kwargs|
        raise EmpireGateway::Unavailable, "gateway went away" if kwargs[:line] == "xdump game *"

        { "lines" => [] }
      end

      patch schedule_admin_game_path(game), params: { game: { schedule_content: "every 60 minutes\n" } }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Schedule updated and reloaded.")
    end

    it "forgets the next update when it couldn't be read after a schedule edit, so the next refresh reads it" do
      game = FactoryBot.create(:game, name: "alpha", container_name: "playempire-game-1",
                                      next_update_at: Time.utc(2026, 11, 12, 2, 0))
      allow(container_manager).to receive(:write_config)
      allow(EmpireGateway).to receive_messages(open_session: { "id" => "s1" }, close_session: nil)

      [ "xdump game *", "xdump updates *" ].each do |failing|
        game.update!(next_update_at: Time.utc(2026, 11, 12, 2, 0))
        allow(EmpireGateway).to receive(:run_command) do |**kwargs|
          raise EmpireGateway::Unavailable, "gateway went away" if kwargs[:line] == failing

          { "lines" => [] }
        end

        patch schedule_admin_game_path(game), params: { game: { schedule_content: "every 60 minutes\n" } }

        expect(game.reload.next_update_at).to be_nil, "still set after #{failing} failed"
      end
    end

    it "keeps the game's update interval in step with the schedule it writes" do
      game = FactoryBot.create(:game, name: "alpha", update_minutes: 10, container_name: "playempire-game-1")
      allow(container_manager).to receive(:write_config)
      allow(EmpireGateway).to receive_messages(open_session: { "id" => "s1" }, run_command: { "lines" => [] },
                                               close_session: nil)

      patch schedule_admin_game_path(game), params: { game: { schedule_content: "every 2 hours\n" } }
      expect(game.reload.update_minutes).to eq(120)

      patch schedule_admin_game_path(game), params: { game: { schedule_content: "2030-01-05 20:00\n" } }
      expect(game.reload.update_minutes).to be_nil
    end

    it "says why, and writes nothing, when the game has no container yet" do
      game = FactoryBot.create(:game, name: "alpha", update_minutes: 10, container_name: nil)
      allow(container_manager).to receive(:write_config)
      allow(EmpireGateway).to receive(:open_session)

      patch schedule_admin_game_path(game), params: { game: { schedule_content: "every 5 minutes\n" } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("no container yet")
      expect(container_manager).not_to have_received(:write_config)
      expect(EmpireGateway).not_to have_received(:open_session)
      expect(game.reload.update_minutes).to eq(10)
    end

    it "says why, rather than failing, when the config can't be written" do
      game = FactoryBot.create(:game, name: "alpha", update_minutes: 10, container_name: "playempire-game-1")
      allow(container_manager).to receive(:write_config).and_raise(ContainerManager::Error, "docker is down")
      allow(EmpireGateway).to receive(:open_session)

      patch schedule_admin_game_path(game), params: { game: { schedule_content: "every 10 minutes\n" } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("Couldn&#39;t write the schedule")
      expect(response.body).to include("docker is down")
      expect(EmpireGateway).not_to have_received(:open_session)
      expect(game.reload.update_minutes).to eq(10)
    end
  end
end
