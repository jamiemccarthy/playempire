require "rails_helper"

RSpec.describe "Plays", type: :request do
  include ActionCable::TestHelper

  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia") }
  let(:stream) { EmpireOutputBroadcast.stream_name(game: "alpha", country: "Freedonia") }
  let(:session) { { "id" => "sess-1", "phase" => "playing" } }

  def sign_in
    post session_path, params: { email_address: user.email_address, password: "password123" }
  end

  describe "GET the play page" do
    it "sends someone who is not signed in to sign in" do
      get game_play_path(game)

      expect(response).to redirect_to(new_session_path)
    end

    it "opens a session with the country's own password and renders the transcript" do
      sign_in
      expect(EmpireGateway).to receive(:open_session)
        .with(game: "alpha", country: "Freedonia", password: country.empire_password)
        .and_return(session)

      get game_play_path(game)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('id="empire-transcript"')
    end

    # A player with no country in this game has nothing to play, and the page
    # would otherwise try to log in as a country that isn't theirs. Claiming
    # one is the thing they need, so send them there rather than to the root.
    it "sends a player with no country in that game to claim one" do
      other = FactoryBot.create(:user)
      post session_path, params: { email_address: other.email_address, password: "password123" }

      get game_play_path(game)

      expect(response).to redirect_to(game_claim_path(game))
    end

    it "404s for a game that does not exist" do
      sign_in

      get game_play_path("nope")

      expect(response).to have_http_status(:not_found)
    end

    it "tells the player when the gateway is not answering" do
      sign_in
      allow(EmpireGateway).to receive(:open_session)
        .and_raise(EmpireGateway::Unavailable, "The game server is not responding.")

      get game_play_path(game)

      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to match(/not responding/)
    end
  end

  describe "POST a command" do
    before do
      sign_in
      allow(EmpireGateway).to receive(:open_session).and_return(session)
    end

    it "sends the line to the gateway" do
      expect(EmpireGateway).to receive(:send_line)
        .with(game: "alpha", session_id: "sess-1", line: "version")

      post game_play_input_path(game), params: { command: { line: "version" } }

      expect(response).to have_http_status(:no_content)
    end

    # Empire never sends a command back, so without this the transcript would
    # show answers with no questions.
    it "echoes the command into the transcript before sending it" do
      allow(EmpireGateway).to receive(:send_line)

      expect { post game_play_input_path(game), params: { command: { line: "census" } } }
        .to have_broadcasted_to(stream)

      expect(ActiveSupport::JSON.decode(broadcasts(stream).last)).to include("census")
    end

    it "ignores an empty line rather than sending one" do
      expect(EmpireGateway).not_to receive(:send_line)

      post game_play_input_path(game), params: { command: { line: "   " } }

      expect(response).to have_http_status(:no_content)
    end

    it "shows the player why a line was refused, in the transcript" do
      allow(EmpireGateway).to receive(:send_line)
        .and_raise(EmpireGateway::Refused, "redirection is not available in this client")

      post game_play_input_path(game), params: { command: { line: "version > /tmp/x" } },
                                       as: :turbo_stream

      expect(ActiveSupport::JSON.decode(broadcasts(stream).last)).to include("redirection")
    end
  end
end
