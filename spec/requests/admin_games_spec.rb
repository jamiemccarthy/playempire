require "rails_helper"

# R-56
RSpec.describe "Admin game actions", type: :request do
  let(:admin) { FactoryBot.create(:user, :admin) }
  let(:container_manager) { instance_double(ContainerManager) }

  def sign_in_as(user)
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  def valid_game_params(overrides = {})
    { name: "alpha", num_countries: 4, world_x: 64, world_y: 32,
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
      allow(orchestrator).to receive(:call).and_raise(GameOrchestrator::Error, "container did not become ready")
      allow(GameOrchestrator).to receive(:new).and_return(orchestrator)

      expect {
        post admin_games_path, params: { game: valid_game_params }
      }.not_to change(Game, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("container did not become ready")
    end
  end

  describe "start and stop" do
    let(:game) { FactoryBot.create(:game, name: "alpha", container_name: "playempire-game-1") }

    it "starts the game's container and redirects to the game" do
      allow(container_manager).to receive(:start)

      post start_admin_game_path(game)

      expect(container_manager).to have_received(:start).with(container_id: "playempire-game-1")
      expect(response).to redirect_to(admin_game_path("alpha"))
      expect(flash[:notice]).to eq("Container started.")
    end

    it "stops the game's container and redirects to the game" do
      allow(container_manager).to receive(:stop)

      post stop_admin_game_path(game)

      expect(container_manager).to have_received(:stop).with(container_id: "playempire-game-1")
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
    it "removes the container and the game row" do
      game = FactoryBot.create(:game, name: "alpha", container_name: "playempire-game-1")
      allow(container_manager).to receive(:destroy)

      expect {
        delete admin_game_path(game)
      }.to change(Game, :count).by(-1)

      expect(container_manager).to have_received(:destroy).with(container_id: "playempire-game-1")
      expect(response).to redirect_to(admin_games_path)
      expect(Game.find_by(name: "alpha")).to be_nil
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
  end

  describe "schedule edit" do
    it "writes the schedule file, then sends reload on a deity session, then closes it" do
      game = FactoryBot.create(:game, name: "alpha")
      calls = []
      allow(File).to receive(:write).and_call_original
      allow(File).to receive(:write).with(Rails.root.join("tmp/empire-configs/alpha/schedule"), anything) do |*args|
        calls << [ :write, args.last ]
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
      expect(calls).to eq([
        [ :write, "every 10 minutes\n" ],
        [ :open_session, Game::DEITY_NAME, true ],
        [ :run_command, "reload" ],
        [ :run_command, "xdump updates" ],
        [ :close_session ]
      ])
    end

    it "keeps the game's update interval in step with the schedule it writes" do
      game = FactoryBot.create(:game, name: "alpha", update_minutes: 10)
      allow(File).to receive(:write).and_call_original
      allow(File).to receive(:write).with(Rails.root.join("tmp/empire-configs/alpha/schedule"), anything)
      allow(EmpireGateway).to receive_messages(open_session: { "id" => "s1" }, run_command: { "lines" => [] },
                                               close_session: nil)

      patch schedule_admin_game_path(game), params: { game: { schedule_content: "every 2 hours\n" } }
      expect(game.reload.update_minutes).to eq(120)

      patch schedule_admin_game_path(game), params: { game: { schedule_content: "2030-01-05 20:00\n" } }
      expect(game.reload.update_minutes).to be_nil
    end

    it "says why, rather than failing, when the game has no config directory to write to" do
      game = FactoryBot.create(:game, name: "alpha", update_minutes: 10)
      allow(File).to receive(:write).and_call_original
      allow(File).to receive(:write).with(Rails.root.join("tmp/empire-configs/alpha/schedule"), anything)
        .and_raise(Errno::ENOENT)
      allow(EmpireGateway).to receive(:open_session)

      patch schedule_admin_game_path(game), params: { game: { schedule_content: "every 10 minutes\n" } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("Couldn&#39;t write the schedule")
      expect(EmpireGateway).not_to have_received(:open_session)
      expect(game.reload.update_minutes).to eq(10)
    end
  end
end
