require "rails_helper"

RSpec.describe "Claims", type: :request do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha", set_up_at: Time.current) }
  let!(:country) do
    FactoryBot.create(:country, game: game, user: nil, number: 1, name: "Country1",
                                capital_x: 32, capital_y: 12)
  end

  def sign_in
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  def claim(name)
    post game_claim_path(game), params: { country: { name: name } }
  end

  before do
    allow(EmpireGateway).to receive(:open_session).and_return({ "id" => "sess-1" })
    allow(EmpireGateway).to receive(:close_session).and_return(true)
    allow(EmpireGateway).to receive(:run_command)
      .and_return({ "lines" => [], "prompt" => { "type" => "command" } })
  end

  describe "GET the claim page" do
    it "sends someone who is not signed in to sign in" do
      get game_claim_path(game)

      expect(response).to redirect_to(new_session_path)
    end

    it "offers the form and says how many countries are left" do
      sign_in

      get game_claim_path(game)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("country_name")
      expect(response.body).to include("1 country still unclaimed")
    end

    it "404s for a game that does not exist" do
      sign_in

      get game_claim_path("nope")

      expect(response).to have_http_status(:not_found)
    end

    # Nothing here to do twice: they have a country, so they want the game.
    it "sends a player who already has a country to the play page" do
      country.update!(user: user, name: "Freedonia")
      sign_in

      get game_claim_path(game)

      expect(response).to redirect_to(game_play_path(game))
    end
  end

  # R-25
  describe "POST a claim" do
    it "hands over a country and sends the player into the game" do
      sign_in

      claim("Freedonia")

      expect(response).to redirect_to(game_play_path(game))
      expect(country.reload).to have_attributes(user_id: user.id, name: "Freedonia")
    end

    it "tells the player where their capital is" do
      sign_in

      claim("Freedonia")

      expect(flash[:notice]).to include("32,12")
    end

    it "sends someone who is not signed in to sign in, and claims nothing" do
      claim("Freedonia")

      expect(response).to redirect_to(new_session_path)
      expect(country.reload.user_id).to be_nil
    end

    it "shows the reason on the form when the name will not do" do
      sign_in

      claim("no spaces allowed")

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("country_name")
      expect(flash[:alert]).to be_present
      expect(country.reload.user_id).to be_nil
    end

    it "shows the reason when the gateway is not answering" do
      sign_in
      allow(EmpireGateway).to receive(:open_session)
        .and_raise(EmpireGateway::Unavailable, "the gateway is not answering")

      claim("Freedonia")

      expect(response).to have_http_status(:unprocessable_content)
      expect(flash[:alert]).to include("not answering")
    end

    it "will not give a second country to a player who has one" do
      other = FactoryBot.create(:country, game: game, user: user, number: 2, name: "Ruritania")
      sign_in

      claim("Freedonia")

      expect(response).to redirect_to(game_play_path(game))
      expect(country.reload.user_id).to be_nil
      expect(other.reload.name).to eq("Ruritania")
    end
  end
end
