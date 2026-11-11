require "rails_helper"

# Common commands, and command lines with unusual characters, sent through the
# play page the way a player sends them and answered from replies recorded
# from a real game (EmpireReplies; re-record with EMPIRE_RECORD=1). Each line
# goes through PlaysController to the gateway, and Empire's output comes back
# through Internal::EmpireOutputsController, so what is checked is what the
# player's page would be sent.
#
# Each example plays a country of its own, so a recording never depends on
# what another example did to the world. Player coordinates are relative to
# the country's capital, which is always 0,0.
RSpec.describe "Empire commands from the play page", type: :request do
  include ActionCable::TestHelper

  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha", status: "running", set_up_at: Time.current) }

  def play_as(name)
    @country = FactoryBot.create(:country, game: game, user: user, number: 1, name: name)
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  def stream = EmpireOutputBroadcast.stream_name(game: game.name, country: @country.name)

  # Sends a line from the command field, as the page's Turbo form does, then
  # delivers what Empire answered.
  def type(line)
    post game_play_input_path(game), params: { command: { line: line } },
                                     headers: { "Accept" => "text/vnd.turbo-stream.html, text/html" }
    expect(response).to have_http_status(:no_content)
    @replies.deliver_gateway_posts
  end

  def messages = broadcasts(stream).map { |message| ActiveSupport::JSON.decode(message) }

  # Each transcript line is its own element; a line break after each keeps
  # Empire's lines apart.
  def text_of(html) = Nokogiri::HTML4.fragment(html.gsub("</div>", "</div>\n")).text

  # Everything appended to the transcript: the player's own lines and Empire's.
  def transcript = messages.select { |html| html.include?(%(target="empire-transcript")) }.map { |html| text_of(html) }.join("\n")

  # The status line beside the command field, where refusals go (D-61).
  def status_line = messages.select { |html| html.include?(%(target="command-status")) }.map { |html| text_of(html) }.join("\n")

  # What the server is waiting for now: [type, question].
  def prompt
    html = messages.reverse.find { |each| each.include?(%(target="empire-prompt")) }
    element = Nokogiri::HTML4.fragment(html).at_css("#empire-prompt")
    [ element["data-prompt-type"], element["data-prompt-text"] ]
  end

  describe "in sanctuary" do
    it "runs census over every sector" do
      @replies = EmpireReplies.use(self, "empire_commands/census_all")
      play_as("Census")

      type("census *")

      # A new country holds its capital and one more sanctuary sector.
      expect(transcript).to include("CENSUS").and match(/^\s*0,0\s+s\s+100%/).and include("2 sectors")
      expect(prompt.first).to eq("command")
    end

    it "keeps the command and Empire's output in the country's command history" do
      @replies = EmpireReplies.use(self, "empire_commands/census_journal")
      play_as("Journal")

      type("census *")

      expect(@country.commands.last.command).to eq("census *")
      expect(@country.commands.last.output_text).to include("CENSUS").and include("2 sectors")
    end

    it "runs resource with a condition containing > and &" do
      @replies = EmpireReplies.use(self, "empire_commands/resource_conditions")
      play_as("Resources")

      type("resource * ?min>50")
      type("resource * ?fert>10&gold<90")

      expect(status_line).to be_empty
      # Both conditions reached Empire and were applied: the first matches
      # both sectors, the second neither.
      expect(transcript).to include("RESOURCE").and include("2 sectors").and include("*: No sector(s)")
      expect(prompt.first).to eq("command")
    end

    it "runs census with Empire's not-equal (#) in a condition and an area range" do
      @replies = EmpireReplies.use(self, "empire_commands/census_odd_selectors")
      play_as("Selectors")

      type("census * ?des#c")
      type("census -2:2,-2:2")

      expect(status_line).to be_empty
      expect(transcript.scan("2 sectors").size).to eq(2)
    end

    it "refuses > and | where they start a word, which Empire would read as redirection" do
      @replies = EmpireReplies.use(self, "empire_commands/redirection_refused")
      play_as("Redirect")

      type("census * > out")
      type("census * |more")

      expect(status_line.scan("redirection is not available in this client").size).to eq(2)
      expect(transcript).not_to include("CENSUS")
    end

    it "shows Empire's refusal of a command not allowed in sanctuary" do
      @replies = EmpireReplies.use(self, "empire_commands/designate_in_sanctuary")
      play_as("Sanctuary")

      type("designate 0,0 m")

      expect(transcript).to include(%("designate" is not a legal command))
      expect(prompt.first).to eq("command")
    end
  end

  describe "after leaving sanctuary" do
    def break_sanctuary(name)
      ->(world) { world.country(name, "break") }
    end

    # A path drawn from the player's own map can run into land the map didn't
    # show. Empire stops there and asks for the rest of the path.
    # R-130
    it "stops a navigate path at land the player hadn't seen and asks for a new one" do
      @replies = EmpireReplies.use(self, "empire_commands/navigate_into_unseen_land") do |world|
        world.country("Sailor", "break")
        cx, cy = world.capital("Sailor").split(",").map(&:to_i)
        at = ->(dx) { "#{cx + dx},#{cy}" }
        # The deity's sector edit: s designation, o owner. Sea at 6,0 and 8,0
        # of the player's own coordinates, and unowned wilderness at 10,0.
        world.deity("edit l #{at.call(6)} s . o 0", "edit l #{at.call(8)} s . o 0", "edit l #{at.call(10)} s - o 0")
        built = world.deity("build ship #{world.capital('Sailor')} fb").to_s
        number = built[/#(\d+)/, 1] or raise "no ship number in #{built}"
        # The ship's edit: L location, m military (its crew), M mobility.
        world.deity("edit ship #{number} L #{at.call(6)} m 10 M 100")
      end
      play_as("Sailor")

      type("navigate 6,0 jjj")

      expect(transcript).to include("can't go to 10,0")
      expect(prompt.first).to eq("argument")
      expect(prompt.last).to include("8,0")
      type("h")
      expect(prompt.first).to eq("command")
    end

    it "designates a sector given everything on one line" do
      @replies = EmpireReplies.use(self, "empire_commands/designate_full", &break_sanctuary("DesignateFull"))
      play_as("DesignateFull")

      type("designate 2,0 g")
      type("census 2,0")

      # Leaving sanctuary made both sectors capitals; census shows the
      # designation and the new one, gold mine, beside it.
      expect(transcript).to match(/^\s*2,0\s+cg\s/)
      expect(prompt.first).to eq("command")
    end

    it "designates a sector asked for one argument at a time" do
      @replies = EmpireReplies.use(self, "empire_commands/designate_step_by_step", &break_sanctuary("DesignateSteps"))
      play_as("DesignateSteps")

      type("designate")
      expect(prompt).to eq([ "argument", "(sects)? " ])
      type("2,0")
      expect(prompt).to eq([ "argument", "2,0 100% capital  desig? " ])
      type("g")
      expect(prompt.first).to eq("command")
      type("census 2,0")

      expect(transcript).to match(/^\s*2,0\s+cg\s/)
    end

    it "stops a command when a question gets an empty answer" do
      @replies = EmpireReplies.use(self, "empire_commands/designate_abandoned", &break_sanctuary("Abandon"))
      play_as("Abandon")

      type("designate")
      expect(prompt.first).to eq("argument")
      type("")

      expect(transcript).to include("Usage: designate <SECTS> <type>")
      expect(prompt.first).to eq("command")
    end

    it "moves civilians given everything on one line, with a path of direction letters" do
      @replies = EmpireReplies.use(self, "empire_commands/move_full", &break_sanctuary("MoveFull"))
      play_as("MoveFull")

      type("move c 0,0 1 jh")

      expect(transcript).to include("127 mob left in 0,0")
      expect(prompt.first).to eq("command")
    end

    it "moves civilians asked for one argument at a time" do
      @replies = EmpireReplies.use(self, "empire_commands/move_step_by_step", &break_sanctuary("MoveSteps"))
      play_as("MoveSteps")

      type("move")
      expect(prompt).to eq([ "argument", "move what? " ])
      type("c")
      expect(prompt).to eq([ "argument", "from sector : " ])
      type("0,0")
      expect(prompt).to eq([ "argument", "Number of civilians to move? (max 1000) " ])
      type("1")
      # The path question shows the neighborhood, then asks with the
      # mobility left, the designation and where the move has reached.
      expect(prompt).to eq([ "argument", "<127.0: c 0,0> " ])
      type("jh")

      expect(transcript).to include("127 mob left in 0,0")
      expect(prompt.first).to eq("command")
    end

    it "sets a threshold given everything on one line, and asked step by step" do
      @replies = EmpireReplies.use(self, "empire_commands/threshold", &break_sanctuary("Threshold"))
      play_as("Threshold")

      type("threshold f 0,0 100")
      expect(prompt.first).to eq("command")

      type("threshold")
      expect(prompt).to eq([ "argument", "What commodity? " ])
      type("i")
      expect(prompt).to eq([ "argument", "(sects)? " ])
      type("0,0")
      expect(prompt).to eq([ "argument", "0,0 capital  threshold? " ])
      type("50")

      expect(prompt.first).to eq("command")
    end

    it "sends > and & to Empire in the answer to a question, where they can't redirect" do
      @replies = EmpireReplies.use(self, "empire_commands/condition_as_an_answer", &break_sanctuary("Answers"))
      play_as("Answers")

      type("designate")
      expect(prompt).to eq([ "argument", "(sects)? " ])
      type("* ?eff>50&civ>10")

      # Empire applied the condition and asks about the first sector it chose.
      expect(status_line).to be_empty
      expect(prompt).to eq([ "argument", "0,0 100% capital  desig? " ])
    end

    it "keeps telegram to the Messages pane" do
      @replies = EmpireReplies.use(self, "empire_commands/telegram_intercepted", &break_sanctuary("Telegrams"))
      play_as("Telegrams")

      type("telegram Telegrams")

      expect(transcript).to include("Not sent. Messages to other countries are sent and read in the Messages pane.")
      expect(prompt.first).to eq("command")
    end

    # Empire's mailbox holds the notices Empire writes itself, such as the one
    # a deity's edit sends; `read` shows them and asks whether to delete them.
    it "reads Empire's own notices, and deletes them when told to" do
      @replies = EmpireReplies.use(self, "empire_commands/read") do |world|
        world.country("Mailbox", "break")
        world.deity("edit c Mailbox b 600")
      end
      play_as("Mailbox")

      type("read")
      expect(transcript).to include("by an act of")
      expect(prompt.first).to eq("argument")
      expect(EmpireCommands::PromptTranslator.translate(prompt.last, command: "read").meaning).to eq("Delete this telegram?")

      type("y")
      expect(prompt.first).to eq("command")
    end

    it "runs budget, which reaches the budget pane" do
      @replies = EmpireReplies.use(self, "empire_commands/budget", &break_sanctuary("Budget"))
      play_as("Budget")

      type("budget")

      expect(transcript).to include("Sector Type")
      expect(prompt.first).to eq("command")
      pane = messages.find { |html| html.include?(%(target="budget-pane")) }
      expect(text_of(pane)).to include("Estimated new treasury").and include("25,346")
    end
  end
end
