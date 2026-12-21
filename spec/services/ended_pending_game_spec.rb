require "rails_helper"

# The creator of a pending game can end it while its container is still being
# built or set up (D-85). Each step that follows reads the row fresh and stops
# rather than bringing the game back.
# R-149
RSpec.describe "A pending game ended before it was ready", type: :service do
  include ActiveJob::TestHelper

  let(:options) { GameOptions.new(name: "beta", num_countries: 3) }
  let(:game) { Game.create!(options.game_attributes) }
  let(:container_manager) { instance_double(ContainerManager) }

  before do
    allow(container_manager).to receive(:status_for).and_return(nil)
    allow(container_manager).to receive(:write_config)
    allow(container_manager).to receive(:create_world)
    allow(container_manager).to receive(:create).and_return("container-abc")
    allow(container_manager).to receive(:start)
    allow(container_manager).to receive(:logs).and_return("Listening on 0.0.0.0\n")
    allow(container_manager).to receive(:read_newcap_script).and_return(nil)
  end

  def end_game_elsewhere
    Game.where(id: game.id).update_all(status: "finished", finished_at: Time.current)
  end

  it "builds nothing when the game was ended before provisioning began" do
    end_game_elsewhere

    GameProvisioner.new(game, options, container_manager: container_manager).call

    expect(container_manager).not_to have_received(:write_config)
    expect(container_manager).not_to have_received(:create)
  end

  it "stops the container instead of starting it when the game was ended while it was created" do
    allow(container_manager).to receive(:create) do
      end_game_elsewhere
      "container-abc"
    end

    GameProvisioner.new(game, options, container_manager: container_manager).call

    expect(container_manager).not_to have_received(:start)
    expect(GameContainerStopJob).to have_been_enqueued.with(game)
  end

  it "skips setup and stops the container when the game was ended before setup began" do
    game.update!(container_name: "playempire-game-#{game.id}")
    end_game_elsewhere
    allow(GameSetup).to receive(:new)

    GameSetupJob.perform_now(game.reload)

    expect(GameSetup).not_to have_received(:new)
    expect(GameContainerStopJob).to have_been_enqueued.with(game)
  end

  it "leaves the game finished when it was ended partway through setup" do
    game.planned_capitals.create!(number: 1, x: 32, y: 12)
    allow(EmpireGateway).to receive(:open_session) { |country:, **| { "id" => "session-#{country}" } }
    allow(EmpireGateway).to receive(:close_session).and_return(true)
    allow(EmpireGateway).to receive(:run_command) do
      end_game_elsewhere
      { "lines" => [], "prompt" => { "type" => "command" } }
    end

    GameSetup.new(game).call

    expect(game.reload.status).to eq("finished")
    expect(game).not_to be_set_up
  end

  it "sends no starting-soon reminder for a game that was ended" do
    game.update!(starts_at: 2.hours.from_now, reminder_offset_minutes: 60, set_up_at: Time.current)
    FactoryBot.create(:game_reservation, game: game, country_name: "Freedonia")
    end_game_elsewhere
    allow(GameMailer).to receive(:with)

    GameReminderJob.perform_now(game.reload)

    expect(GameMailer).not_to have_received(:with)
  end
end
