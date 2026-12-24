require "rails_helper"

# Serving a cached animated slice through the shared history-visibility
# gate: finished games public, running games admin-only.
# R-51
RSpec.describe "Slices", type: :request do
  let(:game) { FactoryBot.create(:game, name: "slices", status: "finished", finished_at: Time.current) }
  let(:running) { FactoryBot.create(:game, name: "live", status: "running") }
  let(:admin) { FactoryBot.create(:user, :admin) }
  let(:player) { FactoryBot.create(:user) }

  def sign_in_as(user)
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  def slice_for(target = game)
    slice = Slice.create!(game: target, centre_x: 1, centre_y: 1, turn_from: 1, turn_to: 1)
    slice.attach_gif("fake-gif")
    slice
  end

  it "redirects to the file for a finished game, signed out" do
    slice = slice_for
    get game_slice_path(game, slice)

    expect(response).to redirect_to(url_for(slice.file))
  end

  it "returns 404 for a running game when signed out" do
    get game_slice_path(running, slice_for(running))
    expect(response).to have_http_status(:not_found)
  end

  it "returns 404 for a player in a running game" do
    sign_in_as(player)
    get game_slice_path(running, slice_for(running))
    expect(response).to have_http_status(:not_found)
  end

  it "serves a running game's slice to an admin" do
    slice = slice_for(running)
    sign_in_as(admin)
    get game_slice_path(running, slice)

    expect(response).to redirect_to(url_for(slice.file))
  end

  it "answers 404 for a running game's slice asked for under a finished game's name" do
    get game_slice_path(game, slice_for(running))

    expect(response).to have_http_status(:not_found)
  end
end
