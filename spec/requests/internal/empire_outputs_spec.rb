require "rails_helper"

RSpec.describe "Internal::EmpireOutputs", type: :request do
  include ActionCable::TestHelper

  let(:secret) { "shared-gateway-secret" }
  let(:country) { "Freedonia" }
  let(:path) { "/internal/games/alpha/countries/#{country}/output" }
  let(:stream) { EmpireOutputBroadcast.stream_name(game: "alpha", country: country) }

  let(:batch) do
    {
      output: {
        kind: "batch",
        lines: [ { kind: "data", runs: [ { text: "Wolfpack Empire 4.4.1", highlight: false } ] } ],
        prompt: { type: "command", minutes: 0, btus: 640 }
      }
    }
  end

  # Action Cable records each message as it would go over the wire, which is
  # JSON-encoded. A batch produces three: any open question removed, the lines
  # appended to the transcript, and the prompt element replaced with what the
  # server is now waiting for (plus a fourth, the new open question, when that
  # is a question).
  def sent_html = broadcasts(stream).map { |message| ActiveSupport::JSON.decode(message) }

  def status_html = sent_html.find { |html| html.include?(%(target="command-status")) }
  def transcript_html = sent_html.find { |html| html.include?(%(target="empire-transcript")) }
  def prompt_html = sent_html.find { |html| html.include?(%(target="empire-prompt")) }

  def headers(token: secret)
    token ? { "Authorization" => "Bearer #{token}" } : {}
  end

  before { allow(ENV).to receive(:[]).and_call_original }

  def with_secret(value)
    allow(ENV).to receive(:[]).with("EMPIRE_GATEWAY_SECRET").and_return(value)
  end

  # R-13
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

    # Four: any open question is cleared, the lines go onto the transcript,
    # the prompt element is replaced with what the server is now waiting for,
    # and the BTU count beside Send is replaced from the command prompt.
    it "sends a batch to that country's stream as four actions" do
      expect { post path, params: batch, as: :json, headers: headers }
        .to have_broadcasted_to(stream).exactly(4).times
    end

    # R-34
    it "updates the BTU count beside Send from a command prompt, and leaves it alone at a question" do
      btu_updates = -> { sent_html.select { |html| html.include?(%(target="command-btus")) } }
      post path, params: batch, as: :json, headers: headers
      expect(btu_updates.call).to contain_exactly(a_string_including("640 BTU"))

      question = { output: { kind: "batch", lines: [],
                             prompt: { type: "argument", text: "(sects)? ", command: "designate" } } }
      post path, params: question, as: :json, headers: headers

      expect(btu_updates.call.size).to eq(1)
    end

    # R-34
    it "renders each line into the transcript" do
      post path, params: batch, as: :json, headers: headers

      expect(transcript_html).to include("Wolfpack Empire 4.4.1")
    end

    # The prompt is what the input needs to know: whether the server wants a
    # command or the answer to a question, and what is left to spend.
    # R-34
    it "replaces the prompt with what the server is waiting for" do
      post path, params: batch, as: :json, headers: headers

      expect(prompt_html).to include(%(data-prompt-type="command"))
    end

    it "names the command that asked a question, from the gateway's prompt" do
      question = { output: { kind: "batch", lines: [],
                             prompt: { type: "argument", text: "<127.0: c 0,0> ", command: "move" } } }
      post path, params: question, as: :json, headers: headers

      expect(prompt_html).to include("Move in progress")
    end

    # R-34
    it "ends the transcript with the open question while it waits for an answer" do
      question = { output: { kind: "batch", lines: [],
                             prompt: { type: "argument", text: "<127.0: c 0,0> ", command: "move" } } }
      post path, params: question, as: :json, headers: headers

      expect(sent_html.last).to include('id="empire-open-question"', "&lt;127.0: c 0,0&gt;", "waiting for your answer")
    end

    # R-34
    it "clears any open question when the command prompt comes back" do
      post path, params: batch, as: :json, headers: headers

      expect(sent_html.first).to include('action="remove"', 'target="empire-open-question"')
    end

    it "sends no prompt when there is none, so a telegram does not clear it" do
      post path, params: { output: { kind: "flash", text: "war declared" } },
                 as: :json, headers: headers

      expect(prompt_html).to be_nil
    end

    it "marks a highlighted run so the page can style it" do
      highlighted = batch.deep_dup
      highlighted[:output][:lines] = [
        { kind: "data", runs: [ { text: "c", highlight: true } ] }
      ]
      post path, params: highlighted, as: :json, headers: headers

      expect(transcript_html).to include(%(<em class="pe-transcript__own">c</em>))
    end

    # Country names and telegram bodies are written by other players and reach
    # this endpoint verbatim.
    it "escapes text that came from the game" do
      dangerous = batch.deep_dup
      dangerous[:output][:lines] = [
        { kind: "data", runs: [ { text: "<script>alert(1)</script>", highlight: false } ] }
      ]
      post path, params: dangerous, as: :json, headers: headers

      expect(transcript_html).not_to include("<script>alert(1)</script>")
      expect(transcript_html).to include("&lt;script&gt;")
    end

    it "passes an asynchronous message straight through" do
      flash_payload = { output: { kind: "flash", text: "Freedonia has declared WAR on you" } }

      post path, params: flash_payload, as: :json, headers: headers

      expect(transcript_html).to include("Freedonia has declared WAR on you")
    end

    # The gateway refuses `execute` and output redirection itself, so it is the
    # one that supplies the sentence. Showing `detail` instead would put a bare
    # file name in the transcript with nothing to say what happened to it.
    it "puts the gateway's sentence on the status line, not in the transcript or scrollback" do
      refusal = { output: { kind: "refused", reason: "execute", detail: "newcap_script",
                            text: "Batch files are not available in this client." } }

      post path, params: refusal, as: :json, headers: headers

      expect(status_html).to include("Batch files are not available in this client.")
      expect(status_html).not_to include("newcap_script")
      expect(transcript_html).to be_nil
      expect(Scrollback.joins(:country).find_by(countries: { name: country })&.full_text.to_s).not_to include("Batch files")
    end

    # R-34
    it "rejects a kind it does not know" do
      post path, params: { output: { kind: "nonsense" } }, as: :json, headers: headers

      expect(response).to have_http_status(:unprocessable_content)
    end

    # The full wiring SanctuaryBreakCapture relies on: this output endpoint is
    # the only place a batch a player triggered by typing `break` themselves
    # ever passes through.
    # R-36
    it "stamps the country's broke_sanctuary_at when the server confirms break" do
      record = FactoryBot.create(:country, game: FactoryBot.create(:game, name: "alpha"), name: "Freedonia")
      break_confirmed = batch.deep_dup
      break_confirmed[:output][:lines] = [
        { kind: "data", runs: [ { text: "0,0 is no longer a sanctuary.", highlight: false } ] }
      ]

      post path, params: break_confirmed, as: :json, headers: headers

      expect(record.reload.broke_sanctuary_at).to be_present
    end

    # The browser works out command help with the country's standing, so the
    # sanctuary hint stops once the break is confirmed, without a reload.
    # R-111
    it "tells the page the country has left sanctuary when the server confirms break" do
      FactoryBot.create(:country, game: FactoryBot.create(:game, name: "alpha"), name: "Freedonia")
      break_confirmed = batch.deep_dup
      break_confirmed[:output][:lines] = [
        { kind: "data", runs: [ { text: "0,0 is no longer a sanctuary.", highlight: false } ] }
      ]

      post path, params: break_confirmed, as: :json, headers: headers

      standing = sent_html.find { |html| html.include?(%(target="command-help-standing")) }
      expect(standing).to include(%(data-sanctuary="false"))
    end
  end

  # R-37
  describe "the command journal" do
    before { with_secret(secret) }

    let!(:game) { FactoryBot.create(:game, name: "alpha", turn: 4) }
    let!(:country_row) { FactoryBot.create(:country, game: game, name: country) }

    def post_with(payload)
      post path, params: { output: payload }, as: :json, headers: headers
    end

    it "persists a command journal record from a batch that carries one, and still broadcasts" do
      with_journal = batch.deep_dup
      with_journal[:output][:journal] = {
        sequence: 7, command: "census", issued_at: "2026-09-23T12:00:00Z"
      }

      post_with(with_journal[:output])

      expect(response).to have_http_status(:no_content)
      record = Command.find_by(game: game, country: country_row, sequence: 7)
      expect(record).to be_present
      expect(record.command).to eq("census")
      expect(record.turn).to eq(4)
      expect(record.command?).to be(true)
      # The output still reached the transcript.
      expect(transcript_html).to be_present
    end

    it "persists an intercepted command as kind intercepted" do
      with_journal = batch.deep_dup
      with_journal[:output][:journal] = {
        sequence: 3, command: "country", issued_at: "2026-09-23T12:00:00Z", intercepted: true
      }

      post_with(with_journal[:output])

      expect(Command.find_by(game: game, country: country_row, sequence: 3).intercepted?).to be(true)
    end

    it "creates no row when a batch carries no journal" do
      post_with(batch[:output])

      expect(response).to have_http_status(:no_content)
      expect(Command.where(game: game, country: country_row).count).to eq(0)
    end

    it "leaves an existing row alone for a repeated sequence (at-most-once)" do
      payload = batch.deep_dup[:output].merge(
        journal: { sequence: 1, command: "move 5 5", issued_at: "2026-09-23T12:00:00Z" }
      )
      post_with(payload)
      post_with(payload)

      expect(Command.where(game: game, country: country_row, sequence: 1).count).to eq(1)
      expect(response).to have_http_status(:no_content)
    end

    it "ignores a journal on a non-batch kind, so an async message records nothing" do
      inform = { kind: "inform", text: "A telegram is waiting." }
      post_with(inform)

      expect(response).to have_http_status(:no_content)
      expect(Command.where(game: game, country: country_row).count).to eq(0)
    end
  end

  # R-34
  describe "muting notifications" do
    before { with_secret(secret) }

    let!(:game) { FactoryBot.create(:game, name: "alpha") }

    def post_inform
      post path,
           params: { output: { kind: "inform", text: "Country Sylvania has changed their relations with you." } },
           as: :json, headers: headers
    end

    # A declaration of war reaches the target as the server's async "telegram
    # arrived" inform. It is Empire's own line, so it reaches the transcript
    # and scrollback whether or not the player paused alerts (D-61); pausing
    # only leaves it unmarked, so it raises no alert.
    it "puts the inform in the transcript, unmarked, for a player who paused alerts" do
      paused = FactoryBot.create(:user, pause_alerts: true)
      FactoryBot.create(:country, game: game, name: country, user: paused)

      expect { post_inform }.to have_broadcasted_to(stream).with { |data|
        expect(data).to include("changed their relations with you")
        expect(data).not_to include("data-alert")
      }
      expect(response).to have_http_status(:no_content)
      expect(Scrollback.count).to eq(1)
    end

    it "marks the inform as an alert for a player who has not paused alerts" do
      FactoryBot.create(:country, game: game, name: country)

      expect { post_inform }.to have_broadcasted_to(stream).with { |data| expect(data).to include('data-alert="inform"') }
      expect(Scrollback.count).to eq(1)
    end

    it "leaves a flash unmarked too for a player who paused alerts" do
      paused = FactoryBot.create(:user, pause_alerts: true)
      FactoryBot.create(:country, game: game, name: country, user: paused)

      expect { post path,
                params: { output: { kind: "flash", text: "urgent" } },
                as: :json, headers: headers }
        .to have_broadcasted_to(stream).with { |data|
          expect(data).to include("urgent")
          expect(data).not_to include("data-alert")
        }
    end
  end
end
