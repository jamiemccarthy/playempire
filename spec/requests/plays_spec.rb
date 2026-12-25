require "rails_helper"

RSpec.describe "Plays", type: :request do
  include ActionCable::TestHelper

  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia") }
  let(:stream) { EmpireOutputBroadcast.stream_name(game: "alpha", country: "Freedonia") }
  # `awaiting` is what the gateway says the server is waiting for. At a command
  # prompt the next line is a command; while a command runs it is an answer.
  let(:session) { { "id" => "sess-1", "phase" => "playing", "awaiting" => "command" } }

  def sign_in
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  describe "GET the play page" do
    it "sends someone who is not signed in to sign in" do
      get game_play_path(game)

      expect(response).to redirect_to(new_session_path)
    end

    # R-79
    it "opens a session with the country's own password and renders the transcript" do
      sign_in
      expect(EmpireGateway).to receive(:open_session)
        .with(game: "alpha", country: "Freedonia", password: country.empire_password, journal_after: 0)
        .and_return(session)

      get game_play_path(game)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('id="empire-transcript"')
    end

    # R-37
    it "tells the gateway where the country's journal ends, so a restarted gateway numbers after it" do
      sign_in
      CommandJournal.record(game: game, country: country, sequence: 41, issued_at: Time.current.iso8601,
                            command: "census", output: [])
      expect(EmpireGateway).to receive(:open_session).with(hash_including(journal_after: 41)).and_return(session)

      get game_play_path(game)
    end

    describe "command history" do
      def command_row(country, sequence, line)
        Command.create!(game: country.game, country: country, sequence: sequence,
                        issued_at: Time.utc(2026, 9, 23, 10, 0, 0) + sequence.minutes, command: line,
                        output: Command.gzip(JSON.generate([])))
      end

      def embedded_history
        attribute = Nokogiri::HTML(response.body).at_css("[data-controller~=command]")["data-command-history-value"]
        JSON.parse(attribute)
      end

      before do
        sign_in
        allow(EmpireGateway).to receive(:open_session).and_return(session)
      end

      # R-92
      it "embeds this country's command lines in this game, oldest first, and no one else's" do
        sylvania = FactoryBot.create(:country, game: game, number: 2, name: "Sylvania")
        other_game = FactoryBot.create(:game, name: "beta")
        elsewhere = FactoryBot.create(:country, game: other_game, user: user, number: 1, name: "Freedonia")
        command_row(country, 1, "census")
        command_row(sylvania, 1, "attack secret")
        command_row(elsewhere, 1, "other game")
        command_row(country, 2, "move 5 5")

        get game_play_path(game)

        expect(embedded_history).to eq([ "census", "move 5 5" ])
      end

      # R-92
      it "drops a line identical to the one before it" do
        command_row(country, 1, "census")
        command_row(country, 2, "census")
        command_row(country, 3, "nation")
        command_row(country, 4, "census")

        get game_play_path(game)

        expect(embedded_history).to eq([ "census", "nation", "census" ])
      end

      # R-92
      it "keeps only the most recent lines, up to Command::HISTORY_LIMIT" do
        (1..(Command::HISTORY_LIMIT + 5)).each { |n| command_row(country, n, "line #{n}") }

        get game_play_path(game)

        expect(embedded_history.length).to eq(Command::HISTORY_LIMIT)
        expect(embedded_history.last).to eq("line #{Command::HISTORY_LIMIT + 5}")
        expect(embedded_history.first).to eq("line 6")
      end
    end

    it "restores the country's scrollback into the transcript" do
      Scrollback.create!(country: country, archive: Scrollback.gzip("old command\n"), recent: "new command\n")
      allow(EmpireGateway).to receive(:open_session).and_return(session)
      sign_in

      get game_play_path(game)

      expect(response.body).to include("old command")
      expect(response.body).to include("new command")
    end

    it "leaves the transcript empty when there is no scrollback yet" do
      allow(EmpireGateway).to receive(:open_session).and_return(session)
      sign_in

      get game_play_path(game)

      expect(Nokogiri::HTML5(response.body).at_css("#empire-transcript").text).to be_blank
    end

    # Reloading mid-question has to come back mid-question. Otherwise the page
    # says the server wants a command, and the sidebar panes — which can only
    # be read at a command prompt — set off fetching something that cannot be
    # answered until the player replies.
    context "when the server is waiting on an answer" do
      let(:session) { { "id" => "sess-1", "phase" => "playing", "awaiting" => "argument" } }

      it "renders the prompt as a question and tells the panes not to fetch" do
        allow(EmpireGateway).to receive(:open_session).and_return(session)
        sign_in

        get game_play_path(game)

        expect(response.body).to include('data-command-asking-value="true"')
        expect(response.body).to include('data-prompt-type="argument"')
      end

      # U-2
      it "shows the open question and the command that asked it, from the gateway" do
        allow(EmpireGateway).to receive(:open_session)
          .and_return(session.merge("question" => "<127.0: c 0,0> ", "command" => "mov"))
        sign_in

        get game_play_path(game)

        expect(response.body).to include("Move in progress")
        expect(response.body).to include("&lt;127.0: c 0,0&gt;")
        expect(response.body).to include('id="empire-open-question"')
        expect(response.body).to include("the path so far ends at 0,0 (capital)")
        expect(response.body).to include('value="Answer"')
      end
    end

    it "tells the panes to fetch when the server is at a command prompt" do
      allow(EmpireGateway).to receive(:open_session).and_return(session)
      sign_in

      get game_play_path(game)

      expect(response.body).to include('data-command-asking-value="false"')
      expect(response.body).to include('data-prompt-type="command"')
    end

    it "offers a rename link only when the :f202608_country_rename flag is on and unused" do
      allow(EmpireGateway).to receive(:open_session).and_return(session)
      sign_in

      get game_play_path(game)
      expect(response.body).not_to include(game_rename_path(game))

      Flipper.enable(:f202608_country_rename)
      get game_play_path(game)
      expect(response.body).to include(game_rename_path(game))

      country.update!(renamed_at: Time.current)
      get game_play_path(game)
      expect(response.body).not_to include(game_rename_path(game))
    end

    # A player with no country in this game has nothing to play, and the page
    # would otherwise try to log in as a country that isn't theirs. The game's
    # page shows where they stand.
    it "sends a player with no country in that game to the game's page" do
      other = FactoryBot.create(:user)
      post session_path, params: { email_address: other.email_address, password: "passwordnjR5ywKTD9IX" }

      get game_play_path(game)

      expect(response).to redirect_to(game_path(game))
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
        .with(game: "alpha", session_id: "sess-1", line: "version", expect: { awaiting: "command" })

      post game_play_input_path(game), params: { command: { line: "version" } }

      expect(response).to have_http_status(:no_content)
    end

    # R-126
    it "sends and echoes a country name typed in the wrong case as the game spells it" do
      country.update_columns(broke_sanctuary_at: Time.current)
      FactoryBot.create(:country, game: game, number: 2, name: "Snugglepup")
      expect(EmpireGateway).to receive(:send_line)
        .with(game: "alpha", session_id: "sess-1", line: "declare hos Snugglepup", expect: { awaiting: "command" })

      post game_play_input_path(game), params: { command: { line: "declare hos snugglepup" } }

      expect(ActiveSupport::JSON.decode(broadcasts(stream).last)).to include("declare hos Snugglepup")
    end

    # Empire never sends a command back, so without this the transcript would
    # show answers with no questions.
    # R-38
    it "echoes the command into the transcript before sending it" do
      allow(EmpireGateway).to receive(:send_line)

      expect { post game_play_input_path(game), params: { command: { line: "census" } } }
        .to have_broadcasted_to(stream)

      expect(ActiveSupport::JSON.decode(broadcasts(stream).last)).to include("census")
    end

    # R-38
    it "ignores an empty line at a command prompt, where Empire would do nothing with it" do
      expect(EmpireGateway).not_to receive(:send_line)

      post game_play_input_path(game), params: { command: { line: "   " } }

      expect(response).to have_http_status(:no_content)
    end

    context "when Empire is waiting for an answer" do
      let(:session) { { "id" => "sess-1", "phase" => "playing", "awaiting" => "argument" } }

      # R-38
      it "sends an empty line as the answer, adding no wording of its own to the transcript" do
        expect(EmpireGateway).to receive(:send_line)
          .with(game: "alpha", session_id: "sess-1", line: "", expect: { awaiting: "argument", question: "" })

        expect { post game_play_input_path(game), params: { command: { line: "" } } }
          .to have_broadcasted_to(stream)

        expect(ActiveSupport::JSON.decode(broadcasts(stream).last)).not_to include("empty answer")
      end

      context "and the gateway reports the question" do
        let(:session) do
          { "id" => "sess-1", "phase" => "playing", "awaiting" => "argument",
            "question" => "<127.0: c 0,0> ", "command" => "move" }
        end

        # R-38
        it "puts the answer on the question's line in place of the open question" do
          allow(EmpireGateway).to receive(:send_line)

          post game_play_input_path(game), params: { command: { line: "h" } }

          sent = broadcasts(stream).map { |message| ActiveSupport::JSON.decode(message) }
          expect(sent.first).to include('action="remove"', 'target="empire-open-question"')
          expect(sent.last).to include("&lt;127.0: c 0,0&gt; <span class=\"pe-transcript__answer\">h</span>")
        end
      end
    end

    # A ship name is stored in Empire and shown to everyone, so a `name` that
    # would store a masked word is refused before it is forwarded.
    # R-38
    it "refuses a name command that would store a masked word, without forwarding it" do
      Word.create!(kind: :replaceable, word: "damn")
      expect(EmpireGateway).not_to receive(:send_line)

      expect { post game_play_input_path(game), params: { command: { line: "name 12 damn" } } }
        .to have_broadcasted_to(stream)

      expect(response).to have_http_status(:no_content)
      expect(ActiveSupport::JSON.decode(broadcasts(stream).last)).to include("not allowed")
    end

    context "when name is asking for the name" do
      let(:session) do
        { "id" => "sess-1", "phase" => "playing", "awaiting" => "argument",
          "question" => "Name? ", "command" => "name" }
      end

      # R-48
      it "refuses an answer that would store a masked word, without forwarding it" do
        Word.create!(kind: :replaceable, word: "damn")
        expect(EmpireGateway).not_to receive(:send_line)

        expect { post game_play_input_path(game), params: { command: { line: "damn boat" } } }
          .to have_broadcasted_to(stream)

        expect(response).to have_http_status(:no_content)
        expect(ActiveSupport::JSON.decode(broadcasts(stream).last)).to include("not allowed")
      end
    end

    it "forwards a clean name command" do
      expect(EmpireGateway).to receive(:send_line)
        .with(game: "alpha", session_id: "sess-1", line: "name 12 Victory", expect: { awaiting: "command" })

      post game_play_input_path(game), params: { command: { line: "name 12 Victory" } }

      expect(response).to have_http_status(:no_content)
    end

    it "shows the player why a line was refused, on the status line" do
      allow(EmpireGateway).to receive(:send_line)
        .and_raise(EmpireGateway::Refused, "redirection is not available in this client")

      post game_play_input_path(game), params: { command: { line: "version > /tmp/x" } },
                                       as: :turbo_stream

      expect(ActiveSupport::JSON.decode(broadcasts(stream).last)).to include("redirection")
    end
  end

  # R-38
  describe "how often a command may be repeated" do
    # Counts live in the controller's cache store, which is a memory store in
    # this environment and lasts the whole run. Without this, one example's
    # allowance would still be spent when the next one starts.
    before { ActionController::Base.cache_store.clear }

    before do
      sign_in
      allow(EmpireGateway).to receive(:open_session).and_return(session)
      allow(EmpireGateway).to receive(:send_line)
    end

    def send_command(line)
      post game_play_input_path(game), params: { command: { line: line } }
    end

    def last_broadcast = ActiveSupport::JSON.decode(broadcasts(stream).last)

    it "refuses a rare command after three in ten minutes" do
      3.times { send_command("announce") }
      expect(EmpireGateway).to have_received(:send_line).exactly(3).times

      send_command("announce")

      expect(EmpireGateway).to have_received(:send_line).exactly(3).times
      expect(last_broadcast).to include("too often")
    end

    # Empire resolves a command by prefix, so an abbreviation has to spend from
    # the same allowance as the whole word.
    it "counts an abbreviation against the same allowance as the whole word" do
      3.times { send_command("ann A message") }

      send_command("announce Another message")

      expect(EmpireGateway).to have_received(:send_line).exactly(3).times
    end

    it "gives diplomacy room for a conversation before refusing" do
      20.times { send_command("telegram 3") }
      expect(EmpireGateway).to have_received(:send_line).exactly(20).times

      send_command("telegram 3")

      expect(EmpireGateway).to have_received(:send_line).exactly(20).times
    end

    # `declare` costs 2 BTUs, too weak a brake on someone rapidly flipping
    # relations to flood another country with declaration notices, so it is
    # held to the same conversational rate as the other diplomacy.
    it "holds declare to the diplomacy rate" do
      20.times { send_command("declare war Sylvania") }
      expect(EmpireGateway).to have_received(:send_line).exactly(20).times

      send_command("declare war Sylvania")

      expect(EmpireGateway).to have_received(:send_line).exactly(20).times
      expect(last_broadcast).to include("too often")
    end

    it "keeps each limited command in its own allowance" do
      3.times { send_command("announce") }

      send_command("name 3 Orca")

      expect(EmpireGateway).to have_received(:send_line).exactly(4).times
    end

    it "leaves ordinary play unlimited" do
      120.times { send_command("move c 0,0 5 jj") }

      expect(EmpireGateway).to have_received(:send_line).exactly(120).times
    end

    # The free maps and listings share one allowance, so switching between
    # them buys nothing.
    it "refuses maps and listings together after a hundred in ten minutes" do
      %w[map census dump cen].cycle.first(100).each { |line| send_command(line) }
      expect(EmpireGateway).to have_received(:send_line).exactly(100).times

      send_command("sdump")

      expect(EmpireGateway).to have_received(:send_line).exactly(100).times
      expect(last_broadcast).to include("You are sending sdump and the other map and listing commands too often")
    end

    it "keeps the listing allowance apart from the others" do
      100.times { send_command("census") }

      send_command("telegram 3")

      expect(EmpireGateway).to have_received(:send_line).exactly(101).times
    end

    it "gives each country its own allowance" do
      3.times { send_command("announce") }

      other_user = FactoryBot.create(:user)
      FactoryBot.create(:country, game: game, user: other_user, number: 2, name: "Sylvania")
      # Signing in is refused while already signed in, so the first player has
      # to leave before the second can arrive.
      delete session_path
      post session_path, params: { email_address: other_user.email_address, password: "passwordnjR5ywKTD9IX" }
      post game_play_input_path(game), params: { command: { line: "announce" } }

      expect(EmpireGateway).to have_received(:send_line).exactly(4).times
    end

    # Both halves matter. That the fourth is refused proves the session was open
    # when the limit was decided, since a limit that could not see the session
    # would never fire. That the fourth still opened one proves the session is
    # opened first rather than in the action the refusal skips.
    it "opens the session before the limits run" do
      3.times { send_command("announce") }
      expect(EmpireGateway).to have_received(:open_session).exactly(3).times

      send_command("announce")

      expect(EmpireGateway).to have_received(:send_line).exactly(3).times
      expect(EmpireGateway).to have_received(:open_session).exactly(4).times
    end

    context "while a command is running and waiting on an answer" do
      let(:session) { { "id" => "sess-1", "phase" => "playing", "awaiting" => "argument" } }

      # A telegram is written a line at a time until a lone ".", and each of
      # those lines arrives here. Their first word is prose: a body line that
      # opens "announce" or "x" is not a command and must not be counted or
      # refused.
      it "reads a line as an answer rather than as a command" do
        6.times { send_command("announce the fleet is moving") }

        expect(EmpireGateway).to have_received(:send_line).exactly(6).times
      end

      it "does not count answers against the relaxed allowance either" do
        25.times { send_command("x more telegram text") }

        expect(EmpireGateway).to have_received(:send_line).exactly(25).times
      end
    end
  end
end

# The play page against replies recorded from a real game (EmpireReplies;
# re-record with EMPIRE_RECORD=1), for what depends on how the gateway reports
# a question Empire is asking.
RSpec.describe "Plays, from a real game", type: :request do
  include ActionCable::TestHelper

  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha", status: "running", set_up_at: Time.current) }

  def play_as(name)
    @country = FactoryBot.create(:country, game: game, user: user, number: 1, name: name)
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  def stream = EmpireOutputBroadcast.stream_name(game: game.name, country: @country.name)

  def type(line)
    post game_play_input_path(game), params: { command: { line: line } },
                                     headers: { "Accept" => "text/vnd.turbo-stream.html, text/html" }
    expect(response).to have_http_status(:no_content)
    @replies.deliver_gateway_posts
  end

  # U-2
  it "comes back mid-question after a reload, naming the command and showing its question" do
    @replies = EmpireReplies.use(self, "plays/reload_mid_question") { |world| world.country("Reloader", "break") }
    play_as("Reloader")
    type("move c 0,0 1")

    get game_play_path(game)

    expect(response.body).to include('data-command-asking-value="true"')
    expect(response.body).to include('data-prompt-type="argument"')
    expect(response.body).to include("Move in progress")
    expect(response.body).to include("&lt;127.0: c 0,0&gt;")

    type("jh")

    sent = broadcasts(stream).map { |message| ActiveSupport::JSON.decode(message) }
    expect(sent).to include(a_string_including(%(&lt;127.0: c 0,0&gt; <span class="pe-transcript__answer">jh</span>)))
  end
end
