require "rails_helper"

RSpec.describe "Reservations", type: :request do
  let(:user) { FactoryBot.create(:user) }
  let(:game) do
    FactoryBot.create(:game, name: "alpha", status: "pending", set_up_at: Time.current,
                              starts_at: 24.hours.from_now)
  end
  let!(:country) do
    FactoryBot.create(:country, game: game, user: nil, number: 1, name: "Country1",
                                capital_x: 32, capital_y: 12)
  end

  def sign_in
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  def reserve(name = "Freedonia")
    post game_game_reservation_path(game), params: { reservation: { country_name: name } }
  end

  def cancel
    delete game_game_reservation_path(game)
  end

  describe "POST create" do
    # R-27
    describe "the reserve form as each page renders it" do
      # Submits the form's own field names, so a form whose names don't match
      # what the controller expects fails here rather than only in a browser.
      def submit_rendered_form(page_path)
        get page_path
        form = Nokogiri::HTML(response.body).at_css("form.pe-reserve-form")
        field = form.at_css("input[type=text]")
        params = form.css("input[type=hidden]").to_h { |input| [ input["name"], input["value"] ] }
        post form["action"], params: params.merge(field["name"] => "Freedonia")
      end

      it "is accepted from the games list" do
        sign_in
        submit_rendered_form(games_path)

        expect(response).to redirect_to(games_path)
        expect(GameReservation.last).to have_attributes(game: game, user: user, country_name: "Freedonia")
      end

      it "is accepted from the game's own page" do
        sign_in
        submit_rendered_form(game_path(game))

        expect(response).to redirect_to(games_path)
        expect(GameReservation.last).to have_attributes(game: game, user: user, country_name: "Freedonia")
      end
    end

    it "sends someone who is not signed in to sign in" do
      reserve
      expect(response).to redirect_to(new_session_path)
    end

    it "creates a reservation and sends the player back to the games list" do
      sign_in
      reserve("Freedonia")

      expect(response).to redirect_to(games_path)
      expect(flash[:notice]).to include("Freedonia")
      expect(GameReservation.last).to have_attributes(
        game: game, user: user, country_name: "Freedonia"
      )
    end

    it "rejects a duplicate reservation from the same user" do
      FactoryBot.create(:game_reservation, game: game, user: user, country_name: "Freedonia")
      sign_in

      reserve("Ruritania")

      expect(response).to redirect_to(games_path)
      expect(flash[:alert]).to be_present
    end

    # R-27
    it "rejects a reservation when the game is full" do
      # One country, one seat — fill it
      FactoryBot.create(:game_reservation, game: game, user: FactoryBot.create(:user), country_name: "Freedonia")
      sign_in

      reserve("Ruritania")

      expect(response).to redirect_to(games_path)
      expect(flash[:alert]).to be_present
    end

    # R-27
    it "rejects a reservation on a game that is not pending" do
      game.update!(status: "running")
      sign_in

      reserve("Freedonia")

      expect(response).to redirect_to(games_path)
      expect(flash[:alert]).to include("not accepting reservations")
    end

    it "rejects a name already taken by a country" do
      country.update!(name: "Freedonia")
      sign_in

      reserve("Freedonia")

      expect(response).to redirect_to(games_path)
      expect(flash[:alert]).to include("already taken")
    end
  end

  describe "DELETE destroy" do
    it "sends someone who is not signed in to sign in" do
      cancel
      expect(response).to redirect_to(new_session_path)
    end

    # R-27
    it "cancels the player's reservation" do
      reservation = FactoryBot.create(:game_reservation, game: game, user: user, country_name: "Freedonia")
      sign_in
      cancel

      expect(response).to redirect_to(games_path)
      expect(flash[:notice]).to include("cancelled")
      expect(reservation.reload.cancelled_at).to be_present
    end

    it "does nothing if the player has no reservation" do
      sign_in
      cancel

      expect(response).to redirect_to(games_path)
      expect(flash[:notice]).to be_nil
    end
  end
end
