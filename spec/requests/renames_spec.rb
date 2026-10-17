require "rails_helper"

RSpec.describe "Renames", type: :request do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha", set_up_at: Time.current) }
  let!(:country) do
    FactoryBot.create(:country, game: game, user: user, number: 1, name: "Country1",
                                 capital_x: 32, capital_y: 12)
  end

  def sign_in
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  def rename(name)
    post game_rename_path(game), params: { country: { name: name } }
  end

  before do
    Flipper.enable(:f202608_country_rename)
    allow(EmpireGateway).to receive(:open_session).and_return({ "id" => "sess-1" })
    allow(EmpireGateway).to receive(:close_session).and_return(true)
    allow(EmpireGateway).to receive(:run_command)
      .and_return({ "lines" => [], "prompt" => { "type" => "command" } })
  end

  describe "GET the rename page" do
    it "sends someone who is not signed in to sign in" do
      get game_rename_path(game)

      expect(response).to redirect_to(new_session_path)
    end

    it "offers the form" do
      sign_in

      get game_rename_path(game)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("country_name")
    end

    it "sends a player with no country in this game to the game's page" do
      other_user = FactoryBot.create(:user, email_address: "other@example.com")
      country.update!(user: other_user)
      sign_in

      get game_rename_path(game)

      expect(response).to redirect_to(game_path(game))
    end

    it "sends a player who has already used the free rename to the play page" do
      country.update!(renamed_at: 1.day.ago)
      sign_in

      get game_rename_path(game)

      expect(response).to redirect_to(game_play_path(game))
      expect(flash[:alert]).to include("already used")
    end
  end

  describe "POST a rename" do
    it "renames the country and sends the player back to it" do
      sign_in

      rename("Freedonia")

      expect(response).to redirect_to(game_play_path(game))
      expect(country.reload).to have_attributes(name: "Freedonia", renamed_at: be_present)
    end

    it "shows the reason on the form when the name will not do" do
      sign_in

      rename("no spaces allowed")

      expect(response).to have_http_status(:unprocessable_content)
      expect(flash[:alert]).to be_present
      expect(country.reload.name).to eq("Country1")
    end

    # R-26
    it "refuses a second rename" do
      country.update!(renamed_at: 1.day.ago)
      sign_in

      rename("Freedonia")

      expect(response).to redirect_to(game_play_path(game))
      expect(country.reload.name).to eq("Country1")
    end

    it "sends someone who is not signed in to sign in, and renames nothing" do
      rename("Freedonia")

      expect(response).to redirect_to(new_session_path)
      expect(country.reload.name).to eq("Country1")
    end
  end

  # R-26
  describe "when the :f202608_country_rename flag is off" do
    before { Flipper.disable(:f202608_country_rename) }

    it "sends the player to the play page instead of the form" do
      sign_in

      get game_rename_path(game)

      expect(response).to redirect_to(game_play_path(game))
    end

    it "renames nothing" do
      sign_in

      rename("Freedonia")

      expect(response).to redirect_to(game_play_path(game))
      expect(country.reload.name).to eq("Country1")
    end
  end
end
