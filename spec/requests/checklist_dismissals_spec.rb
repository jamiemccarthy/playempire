require "rails_helper"

RSpec.describe "Dismissing the first-session checklist", type: :request do
  let(:user) { FactoryBot.create(:user) }
  let(:other_user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  # The rival is created first, with the lower number, so a lookup that grabs
  # the game's first country would pick it instead of the player's own.
  let!(:rival) { FactoryBot.create(:country, game: game, user: other_user, number: 1, name: "Sylvania") }
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 2, name: "Freedonia") }

  def sign_in(as)
    post session_path, params: { email_address: as.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  # R-104
  it "records the dismissal time on the signed-in player's own country only" do
    sign_in(user)

    post game_play_checklist_dismissal_path(game), as: :turbo_stream

    expect(response).to have_http_status(:ok)
    expect(country.reload.checklist_dismissed_at).to be_present
    expect(rival.reload.checklist_dismissed_at).to be_nil
  end

  # R-104
  it "keeps the first dismissal time when dismissed again" do
    first = 2.days.ago.change(usec: 0)
    country.update_columns(checklist_dismissed_at: first)
    sign_in(user)

    post game_play_checklist_dismissal_path(game), as: :turbo_stream

    expect(country.reload.checklist_dismissed_at).to eq(first)
  end

  # R-104
  it "does nothing for a user with no country in the game" do
    stranger = FactoryBot.create(:user)
    sign_in(stranger)

    post game_play_checklist_dismissal_path(game), as: :turbo_stream

    expect(response).to redirect_to(game_path(game))
    expect(Country.where(game: game).where.not(checklist_dismissed_at: nil)).to be_empty
  end

  # R-104
  it "refuses a signed-out request" do
    post game_play_checklist_dismissal_path(game), as: :turbo_stream

    expect(response).not_to have_http_status(:ok)
    expect(country.reload.checklist_dismissed_at).to be_nil
  end

  # R-104
  it "leaves the pane out of the play page once dismissed" do
    allow(EmpireGateway).to receive(:open_session)
      .and_return({ "id" => "sess-1", "phase" => "playing", "awaiting" => "command" })
    sign_in(user)

    get game_play_path(game)
    expect(response.body).to include("First steps")

    post game_play_checklist_dismissal_path(game), as: :turbo_stream
    get game_play_path(game)

    expect(response.body).not_to include("First steps")
  end
end
