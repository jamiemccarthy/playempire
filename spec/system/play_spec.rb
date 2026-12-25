require "rails_helper"

RSpec.describe "Playing a game", type: :system do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia") }
  let(:stream) { EmpireOutputBroadcast.stream_name(game: "alpha", country: "Freedonia") }

  before do
    # The gateway is a separate process holding a real Empire connection. What
    # is under test here is the page, so stand in for it.
    allow(EmpireGateway).to receive(:open_session)
      .and_return({ "id" => "sess-1", "phase" => "playing" })
    allow(EmpireGateway).to receive(:send_line)
  end

  it "says a pane couldn't be read, rather than loading forever, and fills it once a read succeeds" do
    allow(EmpireGateway).to receive(:nation).and_raise(EmpireGateway::Unavailable, "The game server is not responding.")
    allow(EmpireGateway).to receive(:sector_map).and_return([])
    sign_in_as(user)
    visit game_play_path(game)
    wait_for_subscription

    expect(page).to have_css("#nation-pane", text: "Couldn't be read just now. Trying again shortly.")
    expect(page).to have_no_css("#nation-pane", text: "Loading")
    retry_wait = page.evaluate_script(<<~JS)
      (() => {
        const element = document.querySelector('[data-controller~="command"]')
        const controller = window.Stimulus.getControllerForElementAndIdentifier(element, "command")
        return controller.paneRetries.get(document.getElementById("nation-pane"))?.wait
      })()
    JS
    expect(retry_wait).to be > 0

    allow(EmpireGateway).to receive(:nation)
      .and_return({ "country" => { "money" => 27_487 }, "ships" => [], "planes" => [], "land" => [], "nukes" => [] })
    page.execute_script("document.getElementById('nation-pane').reload()")

    expect(page).to have_css("#nation-pane", text: "27,487")
  end

  it "stops retrying a pane that never loads after PANE_RETRY_LIMIT tries, until the next command" do
    allow(EmpireGateway).to receive(:nation).and_raise(EmpireGateway::Unavailable, "The game server is not responding.")
    allow(EmpireGateway).to receive(:sector_map).and_return([])
    sign_in_as(user)
    visit game_play_path(game)
    expect(page).to have_css("#nation-pane", text: "Couldn't be read just now. Trying again shortly.")

    # Short waits, so the real retries run in a moment; then start them again.
    limit = page.evaluate_script(<<~JS)
      (() => {
        const element = document.querySelector('[data-controller~="command"]')
        const controller = window.Stimulus.getControllerForElementAndIdentifier(element, "command")
        controller.constructor.PANE_RETRY_FIRST_MS = 50
        controller.constructor.PANE_RETRY_MAX_MS = 50
        controller.notePaneOutcome(document.getElementById("nation-pane"))
        return controller.constructor.PANE_RETRY_LIMIT
      })()
    JS

    expect(page).to have_css("#nation-pane", text: "Couldn't be read. It will be tried again after your next command.")
    sleep 0.5
    expect(EmpireGateway).to have_received(:nation).exactly(limit + 1).times
  end

  it "keeps a pane's content when a refresh is answered with a page that isn't the pane" do
    allow(EmpireGateway).to receive(:nation)
      .and_return({ "country" => { "money" => 27_487 }, "ships" => [], "planes" => [], "land" => [], "nukes" => [] })
    allow(EmpireGateway).to receive(:sector_map).and_return([])
    sign_in_as(user)
    visit game_play_path(game)
    expect(page).to have_css("#nation-pane", text: "27,487")

    # An HTML page with no matching frame, such as the page a throttled
    # request is sent to, which Turbo would show as "Content missing". (Turbo
    # ignores a reply that isn't HTML, such as rack-attack's plain-text 403.)
    # The refresh goes through the controller, as the page's own refreshes do,
    # and the body is marked once Turbo has found the frame missing, so the
    # checks below wait for the refresh rather than pass before it starts.
    page.execute_script(<<~JS)
      document.addEventListener("turbo:frame-missing", () => document.body.dataset.frameMissing = "", { once: true })
      const realFetch = window.fetch
      window.fetch = (url, options) => String(url).includes("/nation")
        ? Promise.resolve(new Response("<html><body><h1>Slow down</h1></body></html>",
                                       { status: 429, headers: { "Content-Type": "text/html" } }))
        : realFetch(url, options)
      const element = document.querySelector('[data-controller~="command"]')
      window.Stimulus.getControllerForElementAndIdentifier(element, "command").reloadPanesNow()
    JS

    expect(page).to have_css("body[data-frame-missing]", visible: :all)
    expect(page).to have_no_css("#nation-pane[busy]", visible: :all)
    expect(page).to have_no_content("Content missing")
    expect(page).to have_css("#nation-pane", text: "27,487")
  end

  # R-134
  describe "pane refreshes" do
    let(:nation_with_money) do
      ->(money) { { "country" => { "money" => money }, "ships" => [], "planes" => [], "land" => [], "nukes" => [] } }
    end

    def command_controller_js
      %(window.Stimulus.getControllerForElementAndIdentifier(document.querySelector('[data-controller~="command"]'), "command"))
    end

    before do
      allow(EmpireGateway).to receive(:nation).and_return(nation_with_money.call(27_487))
      allow(EmpireGateway).to receive(:sector_map).and_return([])
      sign_in_as(user)
      visit game_play_path(game)
      expect(page).to have_css("#nation-pane", text: "27,487")
    end

    it "reads a loaded pane again once a refresh its rate limit refused has waited out its Retry-After" do
      allow(EmpireGateway).to receive(:nation).and_return(nation_with_money.call(30_000))
      # The first nation read is refused as the rate limit refuses it; the
      # retry goes through to the server.
      page.execute_script(<<~JS)
        const realFetch = window.fetch
        let refused = false
        window.fetch = (url, options) => {
          if (!refused && String(url).includes("/nation")) {
            refused = true
            document.body.dataset.refused = ""
            return Promise.resolve(new Response(null, { status: 429, headers: { "Retry-After": "1" } }))
          }
          return realFetch(url, options)
        }
        #{command_controller_js}.reloadPanesNow()
      JS
      expect(page).to have_css("body[data-refused]", visible: :all)
      expect(page).to have_css("#nation-pane", text: "27,487")

      using_wait_time(5) do
        expect(page).to have_css("#nation-pane", text: "30,000")
      end
    end

    it "sends no pane reads from a hidden page, and refreshes once when it is shown again" do
      reads = 0
      allow(EmpireGateway).to receive(:nation) do
        reads += 1
        nation_with_money.call(30_000)
      end

      page.execute_script(<<~JS)
        window.peVisibility = "hidden"
        Object.defineProperty(document, "visibilityState", { configurable: true, get: () => window.peVisibility })
        document.dispatchEvent(new Event("visibilitychange"))
        #{command_controller_js}.lastPaneReload = 0
        #{command_controller_js}.refreshPanes()
      JS
      sleep 0.5 # a read the page wrongly sent would have reached the server by now
      expect(reads).to eq(0)
      expect(page).to have_css("#nation-pane", text: "27,487")

      page.execute_script(<<~JS)
        window.peVisibility = "visible"
        document.dispatchEvent(new Event("visibilitychange"))
      JS

      expect(page).to have_css("#nation-pane", text: "30,000")
      expect(reads).to eq(1)
    end
  end

  it "shows the game and country" do
    sign_in_as(user)
    visit game_play_path(game)

    expect(page).to have_content("alpha")
    expect(page).to have_content("Freedonia")
  end

  it "moves focus to the command line with Tab when nothing is selected" do
    sign_in_as(user)
    visit game_play_path(game)
    expect(page).to have_field("command_line")
    page.execute_script("document.activeElement.blur()")
    expect(page.evaluate_script("document.activeElement === document.body")).to be(true)

    page.send_keys(:tab)

    expect(page.evaluate_script("document.activeElement && document.activeElement.id")).to eq("command_line")
  end

  it "types a slash into the command line when nothing is selected" do
    sign_in_as(user)
    visit game_play_path(game)
    expect(page).to have_field("command_line")
    page.execute_script("document.activeElement.blur()")

    page.send_keys("/")

    expect(page.evaluate_script("document.activeElement && document.activeElement.id")).to eq("command_line")
    expect(page).to have_field("command_line", with: "/")
  end

  it "sends a command, echoes it into the transcript, and clears the field" do
    sign_in_as(user)
    visit game_play_path(game)

    fill_in "Send", with: "census"
    click_button "Send"

    expect(page).to have_css("#empire-transcript", text: "> census")
    expect(page).to have_field("command_line", with: "")
  end

  # Output arrives over Action Cable rather than in the response to the
  # command, because a command can keep producing output and messages arrive
  # that nobody asked for.
  it "renders output that arrives after the command was sent" do
    sign_in_as(user)
    visit game_play_path(game)
    wait_for_subscription

    EmpireOutputBroadcast.deliver(
      game: "alpha", country: "Freedonia",
      payload: {
        kind: "batch",
        lines: [
          { kind: "data", runs: [ { text: "   0 . - - ", highlight: false },
                                  { text: "c", highlight: true },
                                  { text: " - - 0", highlight: false } ] }
        ],
        prompt: { type: "command", minutes: 0, btus: 640 }
      }
    )

    expect(page).to have_css(".pe-transcript__own", text: "c")
    expect(page).to have_css("#command-btus", text: "640 BTU")
  end

  it "asks for an answer when the server is part way through a command" do
    sign_in_as(user)
    visit game_play_path(game)
    wait_for_subscription

    EmpireOutputBroadcast.deliver(
      game: "alpha", country: "Freedonia",
      payload: { kind: "batch", lines: [], prompt: { type: "argument", text: "Country #: " } }
    )

    expect(page).to have_css("#empire-prompt", text: "Country #:")
    expect(page).to have_field("command_line", placeholder: "Country #:")
  end

  describe "while a command waits for an answer" do
    def ask(text, command: "move")
      EmpireOutputBroadcast.deliver(
        game: "alpha", country: "Freedonia",
        payload: { kind: "batch", lines: [], prompt: { type: "argument", text: text, command: command } }
      )
    end

    def ready
      EmpireOutputBroadcast.deliver(
        game: "alpha", country: "Freedonia",
        payload: { kind: "batch", lines: [], prompt: { type: "command", minutes: 0, btus: 640 } }
      )
    end

    # U-2
    it "says which command is waiting, shows Empire's question and its meaning, and switches Send to Answer" do
      sign_in_as(user)
      visit game_play_path(game)
      wait_for_subscription
      expect(page).to have_css("#empire-prompt #command-context", visible: :all)

      ask("<127.0: c 0,0> ")

      within("#empire-prompt") do
        expect(page).to have_css(".pe-prompt__badge", text: /move in progress/i)
        expect(page).to have_css(".pe-prompt__question", text: "<127.0: c 0,0>")
        expect(page).to have_content("the path so far ends at 0,0 (capital), with 127.0 mobility left")
      end
      expect(page).to have_css("form.pe-command--asking")
      expect(page).to have_button("Answer")
      expect(page).to have_field("command_line", placeholder: /or h to finish here/)

      ready

      expect(page).to have_css("#empire-prompt #command-context", visible: :all)
      expect(page).to have_no_css(".pe-prompt__badge")
      expect(page).to have_no_css("form.pe-command--asking")
      expect(page).to have_button("Send")
    end

    it "ends the transcript with the open question, then shows the answer on its line" do
      allow(EmpireGateway).to receive(:open_session)
        .and_return({ "id" => "sess-1", "phase" => "playing", "awaiting" => "argument",
                      "question" => "<127.0: c 0,0> ", "command" => "move" })
      sign_in_as(user)
      visit game_play_path(game)
      wait_for_subscription

      # Rebuilt on page load from what the gateway kept.
      expect(page).to have_css("#empire-open-question", text: "<127.0: c 0,0> waiting for your answer")

      fill_in "command_line", with: "h"
      click_button "Answer"

      expect(page).to have_css(".pe-transcript__line--question", text: "<127.0: c 0,0> h")
      expect(page).to have_no_css("#empire-open-question")
    end

    # R-103
    it "fills the answer field from a choice button and sends nothing" do
      allow(EmpireGateway).to receive(:open_session)
        .and_return({ "id" => "sess-1", "phase" => "playing", "awaiting" => "argument" })
      allow(EmpireGateway).to receive(:send_line)
      sign_in_as(user)
      visit game_play_path(game)
      wait_for_subscription

      ask("Really scrap 2 ships [n]? ", command: "scrap")
      fill_in "command_line", with: "something typed"
      within("#empire-prompt") { click_button "Yes" }

      expect(page).to have_field("command_line", with: "y")
      expect(page.evaluate_script("document.activeElement.id")).to eq("command_line")
      sleep 0.3
      expect(EmpireGateway).not_to have_received(:send_line)
    end

    it "sends an empty answer only once the question has been on screen a moment" do
      allow(EmpireGateway).to receive(:open_session)
        .and_return({ "id" => "sess-1", "phase" => "playing", "awaiting" => "argument" })
      sign_in_as(user)
      visit game_play_path(game)
      wait_for_subscription

      # Pressing Enter the instant the question lands is taken as a double-tap
      # from the command that asked it, and is not sent.
      page.execute_script(<<~JS)
        document.addEventListener("turbo:before-stream-render", () => {
          setTimeout(() => document.querySelector("form.pe-command").requestSubmit(), 0)
        }, { once: true })
      JS
      ask("<127.0: c 0,0> ")
      expect(page).to have_button("Answer")
      sleep 0.3
      expect(EmpireGateway).not_to have_received(:send_line)

      sleep 0.8
      find_field("command_line").send_keys(:enter)

      expect(page).to have_css(".pe-transcript__line--echo", text: ">")
      expect(page).to have_no_content("empty answer")
      expect(EmpireGateway).to have_received(:send_line)
        .with(game: "alpha", session_id: "sess-1", line: "", expect: { awaiting: "argument", question: "" })
    end
  end

  it "shows the BTUs beside Send from the page's first load, in a blitz too, and keeps them through a question" do
    game.update!(blitz: true)
    allow(EmpireGateway).to receive(:open_session)
      .and_return({ "id" => "sess-1", "phase" => "playing", "awaiting" => "command", "btus" => 637 })
    sign_in_as(user)
    visit game_play_path(game)
    wait_for_subscription

    expect(page).to have_css("form.pe-command #command-btus", text: "637 BTU")
    send_left = page.evaluate_script("document.querySelector('form.pe-command [type=submit]').getBoundingClientRect().right")
    btus_left = page.evaluate_script("document.querySelector('#command-btus').getBoundingClientRect().left")
    expect(btus_left).to be > send_left

    EmpireOutputBroadcast.deliver(
      game: "alpha", country: "Freedonia",
      payload: { kind: "batch", lines: [], prompt: { type: "command", minutes: 0, btus: 640 } }
    )
    expect(page).to have_css("#command-btus", text: "640 BTU")

    EmpireOutputBroadcast.deliver(
      game: "alpha", country: "Freedonia",
      payload: { kind: "batch", lines: [], prompt: { type: "argument", text: "(sects)? ", command: "designate" } }
    )
    expect(page).to have_css("#empire-prompt.pe-prompt--asking")
    expect(page).to have_css("#command-btus", text: "640 BTU")
  end

  describe "command help pane" do
    let!(:country) do
      FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia",
                                   broke_sanctuary_at: Time.current)
    end

    def type_command(text)
      fill_in "command_line", with: text
    end

    # R-60
    it "shows command arguments as the player types" do
      sign_in_as(user)
      visit game_play_path(game)

      type_command("mov")

      expect(page).to have_css(".pe-cmdhelp__command", text: "move")
      expect(page).to have_css(".pe-cmdhelp__args")
    end

    # R-128
    it "works out a command's help in the browser, asking the server only for an info page" do
      sign_in_as(user)
      visit game_play_path(game)
      page.execute_script(<<~JS)
        window.helpInputs = []
        const realFetch = window.fetch
        window.fetch = (url, options) => {
          if (String(url).includes("#{game_command_help_path(game)}")) {
            window.helpInputs.push(new URL(String(url), window.location.origin).searchParams.get("input"))
          }
          return realFetch(url, options)
        }
      JS

      find_field("command_line").send_keys("mov")
      expect(page).to have_css(".pe-cmdhelp__command", text: "move")
      expect(page.evaluate_script("window.helpInputs")).to eq([])

      type_command("info move")
      expect(page).to have_css(".pe-cmdhelp__manual-page")
      expect(page.evaluate_script("window.helpInputs")).to eq([ "info move" ])
    end

    # R-133
    it "shows the context of what is being typed above the command field, and keeps it when Empire prompts" do
      sign_in_as(user)
      visit game_play_path(game)
      wait_for_subscription
      expect(page).to have_css("#command-context", exact_text: "", visible: :all)

      type_command("de")
      expect(page).to have_css("#command-context", exact_text: "declare deliver demobilize designate")

      type_command("des")
      expect(page).to have_css("#command-context", exact_text: "designate <SECTS> <type>")

      type_command("des 0,0 ")
      expect(page).to have_css("#command-context", text: /\A! # % \) \* \+ - a b c/)

      type_command("des 0,0 j")
      expect(page).to have_css("#command-context", exact_text: "j light manufacturing")

      EmpireOutputBroadcast.deliver(
        game: "alpha", country: "Freedonia",
        payload: { kind: "batch", lines: [], prompt: { type: "command", minutes: 0, btus: 640 } }
      )
      expect(page).to have_css("#command-btus", text: "640 BTU")
      expect(page).to have_css("#command-context", exact_text: "j light manufacturing")
    end

    # R-61
    it "boxes an argument typed in the wrong form and hatches the ones after it" do
      sign_in_as(user)
      visit game_play_path(game)

      type_command("move c 10 ")

      expect(page).to have_css(".pe-cmdhelp__arg--invalid", text: "SECT")
      expect(page).to have_css(".pe-cmdhelp__problem", text: '"10" is not a sector, like 0,0')
      expect(page).to have_css(".pe-cmdhelp__arg--blocked", count: 2)
      expect(page).to have_no_css(".pe-cmdhelp__arg--current")

      type_command("move c 0,0 ")
      expect(page).to have_css(".pe-cmdhelp__arg--current", text: "NUM")
      expect(page).to have_no_css(".pe-cmdhelp__arg--invalid")
      expect(page).to have_no_css(".pe-cmdhelp__arg--blocked")
    end

    it "clears when the field is emptied" do
      sign_in_as(user)
      visit game_play_path(game)

      type_command("mov")
      expect(page).to have_css(".pe-cmdhelp__command", text: "move")

      type_command("")
      expect(page).to have_no_css(".pe-cmdhelp__command")
    end

    it "clears when the command is sent" do
      sign_in_as(user)
      visit game_play_path(game)

      type_command("mov")
      expect(page).to have_css(".pe-cmdhelp__command", text: "move")

      find_field("command_line").send_keys(:enter)
      expect(page).to have_field("command_line", with: "")
      expect(page).to have_no_css(".pe-cmdhelp__command")
    end

    # R-60
    it "shows the manual page when the player types 'help move'" do
      sign_in_as(user)
      visit game_play_path(game)

      type_command("help move")

      expect(page).to have_css(".pe-cmdhelp__manual-page")
      expect(page).to have_content("move")
    end

    # R-60
    it "shows the manual page when the player types 'info move'" do
      sign_in_as(user)
      visit game_play_path(game)

      type_command("info move")

      expect(page).to have_css(".pe-cmdhelp__manual-page")
      expect(page).to have_content("move")
    end

    # R-60
    it "shows a not-found message for an unknown topic" do
      sign_in_as(user)
      visit game_play_path(game)

      type_command("info nonexistent")

      expect(page).to have_css(".pe-cmdhelp__message", text: /No manual page/)
    end
  end

  # R-67
  describe "command autocomplete" do
    # A country that broke sanctuary is an active player, so the full NORM set
    # is visible and "move" is a candidate. The base country in this file is a
    # fresh sanctuary country, whose smaller vocabulary would leave "move" out.
    let!(:country) do
      FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia",
                                   broke_sanctuary_at: Time.current)
    end

    # A Tab never leaves the field, whether or not it completes anything.
    def tab_in_command_field
      find_field("command_line").send_keys(:tab)
      expect(page.evaluate_script("document.activeElement && document.activeElement.id")).to eq("command_line")
    end

    it "completes a unique command prefix on Tab" do
      sign_in_as(user)
      visit game_play_path(game)
      fill_in "Send", with: "mov"
      tab_in_command_field

      expect(page).to have_field("command_line", with: "move")
    end

    it "leaves an ambiguous prefix alone" do
      sign_in_as(user)
      visit game_play_path(game)
      fill_in "Send", with: "a"
      tab_in_command_field

      expect(page).to have_field("command_line", with: "a")
    end

    it "leaves an already-complete command alone and does not touch arguments" do
      sign_in_as(user)
      visit game_play_path(game)
      fill_in "Send", with: "move c"
      tab_in_command_field

      expect(page).to have_field("command_line", with: "move c")
    end

    # "ed" starts only a deity command (edit), so a player has no candidate.
    it "does not complete the start of a deity-only command" do
      sign_in_as(user)
      visit game_play_path(game)
      fill_in "Send", with: "ed"
      tab_in_command_field

      expect(page).to have_field("command_line", with: "ed")
    end

    # "rel" begins the deity command reload and the player command relations;
    # only the visible one can be completed to.
    it "completes to the visible command when a deity command shares the prefix" do
      sign_in_as(user)
      visit game_play_path(game)
      fill_in "Send", with: "rel"
      tab_in_command_field

      expect(page).to have_field("command_line", with: "relations")
    end
  end

  describe "pane modals" do
    it "opens Messages as a full-content modal and closes it" do
      sylvania = FactoryBot.create(:country, game: game, number: 2, name: "Sylvania")
      MessageDealer.deliver(game: game, sender: sylvania, kind: :direct,
                            body: "fall back to the capital", to: [ country ])
      sign_in_as(user)
      visit game_play_path(game)

      # Pane titles are uppercased by CSS, and Selenium reports the rendered text.
      within(page.find("h4", text: /messages/i).ancestor("section")) do
        click_button "Open"
      end

      # The dialog shows the full messages page (its compose form and inbox),
      # fetched into the modal's frame — not a summary.
      expect(page).to have_css("dialog:modal .pe-messages__compose")
      expect(page).to have_content("fall back to the capital")

      click_button "Close"
      expect(page).to have_no_css("dialog:modal")
      expect(page).to have_no_css(".pe-messages__compose")
    end

    it "shows the Nation pane inline and opens the full record in a modal" do
      allow(EmpireGateway).to receive(:nation)
        .and_return({ "country" => {}, "ships" => [], "planes" => [], "land" => [], "nukes" => [] })
      sign_in_as(user)
      visit game_play_path(game)

      # Inline in the sidebar, before anything is clicked: the stats show and
      # the unit rosters are cropped out.
      expect(page).to have_css("#nation-pane .pe-nation__stat", text: /money/i)
      expect(page).to have_no_css("#nation-pane .pe-nation__roster")

      within(page.find("h4", text: /nation/i).ancestor("section")) do
        click_button "Open"
      end

      # The modal is the same frame, shown whole — rosters included.
      expect(page).to have_css("dialog:modal .pe-nation__roster", text: /ships/i)

      page.send_keys(:escape)
      expect(page).to have_no_css("dialog:modal")
      expect(page).to have_css("#nation-pane .pe-nation__stat", text: /money/i)
    end

    describe "the manual, from Command help" do
      def type_command(text)
        fill_in "command_line", with: text
      end

      it "opens the whole manual and browses it without leaving the play page" do
        sign_in_as(user)
        visit game_play_path(game)

        within(page.find("h4", text: /command help/i).ancestor("section")) do
          click_button "Open"
        end
        expect(page).to have_css("dialog:modal h1", text: "Empire Manual")

        within("dialog:modal") { click_link "move", exact: true }
        expect(page).to have_css("dialog:modal h1", text: "MOVE")

        # A see-also link to a subject, which Empire's build generates rather
        # than ships as a page.
        within("dialog:modal") { click_link "Transportation" }
        expect(page).to have_css("dialog:modal h1", text: "Transportation")
        expect(page).to have_current_path(game_play_path(game))

        click_button "Close"
        expect(page).to have_no_css("dialog:modal")
      end

      # R-172
      it "shows the credits in the modal without leaving the play page" do
        sign_in_as(user)
        visit game_play_path(game)

        within(page.find("h4", text: /command help/i).ancestor("section")) do
          click_button "Open"
        end
        within("dialog:modal") { click_link "Credits and history" }
        expect(page).to have_css("dialog:modal h1", text: "Credits and history")
        expect(page).to have_current_path(game_play_path(game))

        within("dialog:modal") { click_button "Back" }
        expect(page).to have_css("dialog:modal h1", text: "Empire Manual")
      end

      def manual_scroll_top
        page.evaluate_script("document.querySelector('dialog:modal .pe-modal__scroll').scrollTop")
      end

      # What the Command help dialog shows the moment Open is clicked, read in
      # the same tick as the click, before any page could have arrived.
      def manual_on_open
        page.evaluate_script(<<~JS).squish
          (() => {
            const section = document.querySelector("section.pe-shell__cmdhelp")
            const open = [...section.querySelectorAll("h4 button")].find((button) => button.textContent.trim() === "Open")
            open.click()
            return document.querySelector("turbo-frame#manual-modal").textContent
          })()
        JS
      end

      it "opens on a loading line rather than the page last read, and still loads a page it already had" do
        sign_in_as(user)
        visit game_play_path(game)

        within(page.find("h4", text: /command help/i).ancestor("section")) do
          click_button "Open"
        end
        expect(page).to have_css("dialog:modal h1", text: "Empire Manual")
        within("dialog:modal") { click_link "move", exact: true }
        expect(page).to have_css("dialog:modal h1", text: "MOVE")
        click_button "Close"

        expect(manual_on_open).to eq("Loading…")
        expect(page).to have_css("dialog:modal h1", text: "Empire Manual")

        # The frame's src is the index already; the page must still come back.
        click_button "Close"
        expect(manual_on_open).to eq("Loading…")
        expect(page).to have_css("dialog:modal h1", text: "Empire Manual")
      end

      it "keeps its height when a search finds little" do
        sign_in_as(user)
        visit game_play_path(game)

        within(page.find("h4", text: /command help/i).ancestor("section")) do
          click_button "Open"
        end
        expect(page).to have_css("dialog:modal .pe-manual__subjects")
        dialog_height = -> { page.evaluate_script("document.querySelector('dialog:modal').getBoundingClientRect().height") }
        full = dialog_height.call

        find_field("manual-search").send_keys("zzyzx")
        expect(page).to have_css("turbo-frame#manual-modal[complete][src*='q=zzyzx']")

        expect(dialog_height.call).to eq(full)
      end

      it "goes back through the pages read since it was opened, to where each was left" do
        sign_in_as(user)
        visit game_play_path(game)

        within(page.find("h4", text: /command help/i).ancestor("section")) do
          click_button "Open"
        end
        expect(page).to have_css("dialog:modal h1", text: "Empire Manual")
        expect(page).to have_no_button("Back")

        # Scroll down to the link the way a reader would, so the click has no
        # reason to scroll the manual itself.
        move_link = within("dialog:modal") { find_link("move", exact: true) }
        page.execute_script("arguments[0].scrollIntoView({ block: 'center' })", move_link)
        left_at = manual_scroll_top
        expect(left_at).to be > 0
        move_link.click
        expect(page).to have_css("dialog:modal h1", text: "MOVE")
        expect(manual_scroll_top).to eq(0)
        within("dialog:modal") { click_link "Transportation" }
        expect(page).to have_css("dialog:modal h1", text: "Transportation")

        click_button "Back"
        expect(page).to have_css("dialog:modal h1", text: "MOVE")
        click_button "Back"
        expect(page).to have_css("dialog:modal h1", text: "Empire Manual")
        expect(manual_scroll_top).to be_within(5).of(left_at)
        expect(page).to have_no_button("Back")

        # Reopening starts a fresh history.
        within("dialog:modal") { click_link "move", exact: true }
        expect(page).to have_button("Back")
        click_button "Close"
        within(page.find("h4", text: /command help/i).ancestor("section")) do
          click_button "Open"
        end
        expect(page).to have_css("dialog:modal h1", text: "Empire Manual")
        expect(page).to have_no_button("Back")
      end

      it "opens at the page for the command being typed, even before the pane has looked it up" do
        sign_in_as(user)
        visit game_play_path(game)

        type_command("cen *")
        within(page.find("h4", text: /command help/i).ancestor("section")) do
          click_button "Open"
        end

        expect(page).to have_css("dialog:modal h1", text: "CENSUS")
        click_button "Close"

        type_command("")
        within(page.find("h4", text: /command help/i).ancestor("section")) do
          click_button "Open"
        end
        expect(page).to have_css("dialog:modal h1", text: "Empire Manual")
      end

      it "puts what the player types on the manual's front page into its search field" do
        sign_in_as(user)
        visit game_play_path(game)

        within(page.find("h4", text: /command help/i).ancestor("section")) do
          click_button "Open"
        end
        expect(page).to have_css("dialog:modal .pe-manual__subjects")
        expect(page).to have_css("#manual-search:focus")
        page.send_keys("mo")

        expect(page).to have_field("manual-search", with: "mo")
        expect(page).to have_field("command_line", with: "", visible: :all)
      end

      it "searches as the player types, keeping the field, with the searches as one step for Back" do
        sign_in_as(user)
        visit game_play_path(game)

        within(page.find("h4", text: /command help/i).ancestor("section")) do
          click_button "Open"
        end
        expect(page).to have_css("dialog:modal .pe-manual__subjects")
        expect(page).to have_no_button("Search")

        field = find_field("manual-search")
        field.send_keys("mo")
        # The subject list shows only when there is no search, so its going
        # away is the search having run with nothing pressed.
        expect(page).to have_no_css("dialog:modal .pe-manual__subjects")
        field.send_keys("ve")
        expect(page).to have_css("turbo-frame#manual-modal[complete][src*='q=move']")
        expect(page).to have_current_path(game_play_path(game))
        expect(find_field("manual-search").value).to eq("move")
        expect(page.evaluate_script("document.activeElement.id")).to eq("manual-search")
        expect(page).to have_no_button("Back")

        within("dialog:modal") { click_link "move", exact: true }
        expect(page).to have_css("dialog:modal h1", text: "MOVE")
        click_button "Back"
        expect(page).to have_no_css("dialog:modal .pe-manual__subjects")
        expect(find_field("manual-search").value).to eq("move")
        expect(page).to have_no_button("Back")
      end

      it "opens at the page 'help move' shows" do
        sign_in_as(user)
        visit game_play_path(game)

        type_command("help move")
        within(".pe-cmdhelp__manual-page") { click_link "open" }

        expect(page).to have_css("dialog:modal h1", text: "MOVE")
        expect(page).to have_current_path(game_play_path(game))
      end
    end
  end
end
