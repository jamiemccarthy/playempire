require "rails_helper"

# R-146
RSpec.describe "The creator ending their game", type: :request do
  include ActiveJob::TestHelper

  let(:creator) { FactoryBot.create(:user) }

  def sign_in_as(user)
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  before do
    allow(EmpireGateway).to receive(:capture_world).and_raise(EmpireGateway::Unavailable, "no server")
  end

  it "finishes a running game, recording the creator and the default reason" do
    game = FactoryBot.create(:game, created_by: creator, status: "running", set_up_at: Time.current)
    sign_in_as(creator)

    post game_ending_path(game), params: { ending: { reason: "" } }

    game.reload
    expect(game).to be_finished
    expect(game.finished_by).to eq(creator)
    expect(game.ending_reason).to eq("Ended by the player who created it.")
    expect(response).to redirect_to(game_path(game))
  end

  it "records the reason the creator gave" do
    game = FactoryBot.create(:game, created_by: creator, status: "running", set_up_at: Time.current)
    sign_in_as(creator)

    post game_ending_path(game), params: { ending: { reason: "Nobody came" } }

    expect(game.reload.ending_reason).to eq("Nobody came")
  end

  it "refuses a reason containing a word on a moderation list, and leaves the game running" do
    Word.create!(kind: :serious, word: "bastard")
    game = FactoryBot.create(:game, created_by: creator, status: "running", set_up_at: Time.current)
    sign_in_as(creator)

    post game_ending_path(game), params: { ending: { reason: "You bastard" } }

    expect(response).to redirect_to(game_path(game))
    expect(flash[:alert]).to include("isn't allowed")
    expect(game.reload).to be_running
  end

  it "refuses a long reason whose truncation would form a word on a moderation list" do
    Word.create!(kind: :serious, word: "bastard")
    game = FactoryBot.create(:game, created_by: creator, status: "running", set_up_at: Time.current)
    sign_in_as(creator)
    # Truncated to REASON_MAX_LENGTH, this ends "bastard...", which the list matches.
    reason = "#{"x" * (GameEndingsController::REASON_MAX_LENGTH - 11)} bastardly words"

    post game_ending_path(game), params: { ending: { reason: reason } }

    expect(flash[:alert]).to include("isn't allowed")
    expect(game.reload).to be_running
  end

  it "finishes a pending game with no standings, without reading the world" do
    game = FactoryBot.create(:game, created_by: creator, status: "pending")
    sign_in_as(creator)

    post game_ending_path(game), params: { ending: { reason: "" } }

    expect(game.reload).to be_finished
    expect(game.standings).to be_nil
    expect(EmpireGateway).not_to have_received(:capture_world)
  end

  it "frees the creator's slot" do
    game = FactoryBot.create(:game, created_by: creator, status: "running", set_up_at: Time.current)
    sign_in_as(creator)

    expect {
      post game_ending_path(game), params: { ending: { reason: "" } }
    }.to change { Game.pending_or_running.where(created_by: creator).count }.from(1).to(0)
  end

  it "gives another player a 404 and leaves the game alone" do
    game = FactoryBot.create(:game, created_by: creator, status: "running", set_up_at: Time.current)
    sign_in_as(FactoryBot.create(:user))

    post game_ending_path(game), params: { ending: { reason: "" } }

    expect(response).to have_http_status(:not_found)
    expect(game.reload).to be_running
  end

  it "gives an admin who isn't the creator a 404 too" do
    game = FactoryBot.create(:game, created_by: creator, status: "running", set_up_at: Time.current)
    sign_in_as(FactoryBot.create(:user, :admin))

    post game_ending_path(game), params: { ending: { reason: "" } }

    expect(response).to have_http_status(:not_found)
    expect(game.reload).to be_running
  end

  it "says so, and changes nothing, for a game that is already finished" do
    game = FactoryBot.create(:game, created_by: creator, status: "finished", finished_at: 1.day.ago,
                                    ending_reason: "Over")
    sign_in_as(creator)

    post game_ending_path(game), params: { ending: { reason: "" } }

    expect(response).to redirect_to(game_path(game))
    expect(flash[:alert]).to include("not pending or running")
    expect(game.reload.ending_reason).to eq("Over")
  end

  it "shows the end form on the game's page to the creator only" do
    game = FactoryBot.create(:game, created_by: creator, status: "running", set_up_at: Time.current)

    sign_in_as(creator)
    get game_path(game)
    expect(response.body).to include("End this game")

    delete session_path
    sign_in_as(FactoryBot.create(:user))
    get game_path(game)
    expect(response.body).not_to include("End this game")
  end
end
