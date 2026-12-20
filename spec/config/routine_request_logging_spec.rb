require "rails_helper"

# Guards config/initializers/routine_request_logging.rb.
RSpec.describe "Logging of the play page's own requests", type: :request do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia") }

  before do
    allow(EmpireGateway).to receive(:sessions).and_return([])
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  # The "Completed" lines a controller logs at the given level.
  def completed_lines(controller, level: :info)
    log = SemanticLogger::Test::CaptureLogEvents.new(level: level)
    allow(controller).to receive(:logger).and_return(log)
    yield
    log.events.map(&:message).grep(/\ACompleted/)
  end

  it "leaves a heartbeat and a transcript fetch out at production's level" do
    expect(completed_lines(SeenController) { post game_play_seen_path(game) }).to be_empty
    expect(response).to have_http_status(:no_content)
    expect(completed_lines(TranscriptsController) { get game_play_transcript_path(game, after: 0) }).to be_empty
    expect(response).to have_http_status(:ok)
  end

  it "logs them at debug" do
    expect(completed_lines(SeenController, level: :debug) { post game_play_seen_path(game) }).to eq([ "Completed #create" ])
    expect(completed_lines(TranscriptsController, level: :debug) { get game_play_transcript_path(game, after: 0) }).to eq([ "Completed #show" ])
  end

  it "still logs one that fails" do
    expect(completed_lines(TranscriptsController) { get game_play_transcript_path("no-such-game", after: 0) }).to eq([ "Completed #show" ])
    expect(response).to have_http_status(:not_found)
  end

  it "still logs one that is redirected" do
    delete session_path

    expect(completed_lines(SeenController) { post game_play_seen_path(game) }).to eq([ "Completed #create" ])
    expect(response).to have_http_status(:found)
  end

  it "leaves other controllers alone" do
    expect(completed_lines(GamesController) { get games_path }).to eq([ "Completed #index" ])
  end
end
