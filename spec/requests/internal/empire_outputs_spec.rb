require "rails_helper"

RSpec.describe "Internal::EmpireOutputs", type: :request do
  include ActionCable::TestHelper

  let(:secret) { "shared-gateway-secret" }
  let(:session_id) { "0123456789abcdef" }
  let(:path) { "/internal/games/alpha/sessions/#{session_id}/output" }
  let(:stream) { EmpireOutputBroadcast.stream_name(session_id) }

  let(:batch) do
    {
      output: {
        kind: "batch",
        lines: [ { kind: "data", runs: [ { text: "Wolfpack Empire 4.4.1", highlight: false } ] } ],
        prompt: { type: "command", minutes: 0, btus: 640 }
      }
    }
  end

  # Action Cable records the message as it would go over the wire, which is
  # JSON-encoded. Decode it to get back the Turbo Stream markup.
  def last_broadcast = ActiveSupport::JSON.decode(broadcasts(stream).last)

  def headers(token: secret)
    token ? { "Authorization" => "Bearer #{token}" } : {}
  end

  before { allow(ENV).to receive(:[]).and_call_original }

  def with_secret(value)
    allow(ENV).to receive(:[]).with("EMPIRE_GATEWAY_SECRET").and_return(value)
  end

  describe "authentication" do
    it "accepts a request carrying the shared secret" do
      with_secret(secret)
      post path, params: batch, as: :json, headers: headers

      expect(response).to have_http_status(:no_content)
    end

    it "refuses a request with no Authorization header" do
      with_secret(secret)
      post path, params: batch, as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it "refuses a request carrying the wrong secret" do
      with_secret(secret)
      post path, params: batch, as: :json, headers: headers(token: "wrong")

      expect(response).to have_http_status(:unauthorized)
    end

    # Failing open would mean an unconfigured deploy accepting anything that
    # reached it.
    it "refuses everything when no secret is configured" do
      with_secret(nil)
      post path, params: batch, as: :json, headers: headers(token: "")

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "the launch gate" do
    # ApplicationController 404s every path but "/" until the site opens. This
    # endpoint must keep working before launch, which is why it descends from
    # ActionController::API instead.
    it "still accepts output while the site is still gated" do
      Flipper.disable(:f202608_launched)
      with_secret(secret)
      post path, params: batch, as: :json, headers: headers

      expect(response).to have_http_status(:no_content)
    end
  end

  describe "broadcasting" do
    before { with_secret(secret) }

    it "appends the batch to that session's stream" do
      expect { post path, params: batch, as: :json, headers: headers }
        .to have_broadcasted_to(stream).exactly(:once)
    end

    it "renders each line into the transcript" do
      post path, params: batch, as: :json, headers: headers

      expect(last_broadcast).to include("Wolfpack Empire 4.4.1")
      expect(last_broadcast).to include('target="empire-transcript"')
    end

    it "marks a highlighted run so the page can style it" do
      highlighted = batch.deep_dup
      highlighted[:output][:lines] = [
        { kind: "data", runs: [ { text: "c", highlight: true } ] }
      ]
      post path, params: highlighted, as: :json, headers: headers

      expect(last_broadcast).to include('<em class="empire-hl">c</em>')
    end

    # Country names and telegram bodies are written by other players and reach
    # this endpoint verbatim.
    it "escapes text that came from the game" do
      dangerous = batch.deep_dup
      dangerous[:output][:lines] = [
        { kind: "data", runs: [ { text: "<script>alert(1)</script>", highlight: false } ] }
      ]
      post path, params: dangerous, as: :json, headers: headers

      expect(last_broadcast).not_to include("<script>alert(1)</script>")
      expect(last_broadcast).to include("&lt;script&gt;")
    end

    it "passes an asynchronous message straight through" do
      flash_payload = { output: { kind: "flash", text: "Freedonia has declared WAR on you" } }

      post path, params: flash_payload, as: :json, headers: headers

      expect(last_broadcast).to include("Freedonia has declared WAR on you")
    end

    it "rejects a kind it does not know" do
      post path, params: { output: { kind: "nonsense" } }, as: :json, headers: headers

      expect(response).to have_http_status(:unprocessable_content)
    end
  end
end
