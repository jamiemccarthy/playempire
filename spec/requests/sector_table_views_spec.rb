require "rails_helper"

RSpec.describe "Recording that the player scrolled to the sector table", type: :request do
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
  it "records the time on the signed-in player's own country only, and refreshes the checklist" do
    sign_in(user)
    stream = EmpireOutputBroadcast.stream_name(game: "alpha", country: "Freedonia")

    expect { post game_play_sector_table_view_path(game) }.to have_broadcasted_to(stream).with { |data|
      expect(data).to include("checklist-pane")
    }

    expect(response).to have_http_status(:no_content)
    expect(country.reload.sector_table_viewed_at).to be_present
    expect(rival.reload.sector_table_viewed_at).to be_nil
  end

  # R-104
  it "keeps the first time when posted again" do
    first = 2.days.ago.change(usec: 0)
    country.update_columns(sector_table_viewed_at: first)
    sign_in(user)

    post game_play_sector_table_view_path(game)

    expect(country.reload.sector_table_viewed_at).to eq(first)
  end

  # R-104
  it "does nothing for a user with no country in the game" do
    sign_in(FactoryBot.create(:user))

    post game_play_sector_table_view_path(game)

    expect(response).to redirect_to(game_path(game))
    expect(Country.where(game: game).where.not(sector_table_viewed_at: nil)).to be_empty
  end

  # R-104
  it "refuses a signed-out request" do
    post game_play_sector_table_view_path(game)

    expect(response).not_to have_http_status(:no_content)
    expect(country.reload.sector_table_viewed_at).to be_nil
  end
end
