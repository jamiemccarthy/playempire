require "rails_helper"

# The websocket is cut in the page itself: its event handlers are taken off, as
# when a network dies without closing the connection, so the page neither
# receives anything nor learns that the connection is gone.
RSpec.describe "The transcript across a lost websocket", type: :system do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia") }
  let(:sessions) { [] }

  before do
    allow(EmpireGateway).to receive(:open_session).and_return({ "id" => "sess-1", "phase" => "playing", "awaiting" => "command" })
    allow(EmpireGateway).to receive(:sessions) { sessions }
  end

  def open_play_page
    sign_in_as(user)
    visit game_play_path(game)
    expect(page).to have_css("turbo-cable-stream-source[connected]", visible: :all)
    page.evaluate_async_script(<<~JS)
      const done = arguments[0]
      import("@hotwired/turbo-rails").then(({ cable }) => cable.getConsumer()).then((consumer) => {
        window.cableConnection = consumer.connection
        done(true)
      })
    JS
    deliver_line("before")
    expect(page).to have_css("#empire-transcript", text: "before")
    settle
  end

  # The page fetches when it first connects too, and that fetch would bring in
  # output a spec means to lose.
  def settle
    Timeout.timeout(Capybara.default_max_wait_time) { sleep 0.05 while page.evaluate_script(<<~JS) }
      window.Stimulus.getControllerForElementAndIdentifier(document.getElementById("empire-transcript"), "transcript").fetching
    JS
  end

  def cut = page.execute_script("window.cableConnection.uninstallEventHandlers()")
  def reconnect = page.execute_script("window.cableConnection.reopen()")
  def restore = page.execute_script("window.cableConnection.installEventHandlers()")

  def deliver(**payload) = EmpireOutputBroadcast.deliver(game: "alpha", country: "Freedonia", payload: payload)

  def deliver_line(text, **rest)
    deliver(kind: "batch", lines: [ { kind: "data", runs: [ { text: text, highlight: false } ] } ], **rest)
  end

  def transcript_lines = page.all("#empire-transcript .pe-transcript__line").map(&:text)

  # Each cut waits until the output it is to lose has gone out on the old
  # connection: the async adapter delivers from its own thread.
  def lose
    settle
    cut
    yield
    sleep 0.3
  end

  # R-138
  it "fills in what was sent while the connection was dead, in order and once" do
    open_play_page

    lose do
      EmpireOutputBroadcast.echo(game: "alpha", country: "Freedonia", line: "build s 7,-1 frg")
      deliver_line("frigate #3 built in sector 7,-1")
    end
    expect(transcript_lines).to eq([ "before" ])
    reconnect

    expect(page).to have_css("#empire-transcript", text: "frigate #3 built")
    deliver_line("after")
    expect(page).to have_css("#empire-transcript", text: "after")
    expect(transcript_lines).to eq([ "before", "> build s 7,-1 frg", "frigate #3 built in sector 7,-1", "after" ])

    shown = transcript_lines
    visit game_play_path(game)
    expect(page).to have_css("#empire-transcript", text: "after")
    expect(transcript_lines).to eq(shown)
  end

  # R-138
  it "notices a lost output when the next one arrives, with no reconnect" do
    open_play_page

    lose { deliver_line("lost") }
    restore
    deliver_line("after")

    expect(page).to have_css("#empire-transcript", text: "lost")
    expect(transcript_lines).to eq(%w[before lost after])
  end

  # R-138
  it "shows an output once when its broadcast arrives after a fetch already brought it" do
    open_play_page
    payload = { kind: "echo", text: "census" }

    saved_at = nil
    lose { saved_at = ScrollbackCapture.append(game: "alpha", country: "Freedonia", payload: payload) }
    reconnect
    expect(page).to have_css("#empire-transcript", text: "> census")

    Turbo::StreamsChannel.broadcast_append_to(
      EmpireOutputBroadcast.stream_name(game: "alpha", country: "Freedonia"),
      target: EmpireOutputBroadcast::TRANSCRIPT, partial: "empire/outputs/output",
      locals: { payload: payload, saved_at: saved_at }
    )
    deliver_line("after")

    expect(page).to have_css("#empire-transcript", text: "after")
    expect(transcript_lines).to eq([ "before", "> census", "after" ])
  end

  # R-138
  it "shows a question asked while the connection was dead, and returns to a command when one was answered" do
    open_play_page
    question = { "country" => "Freedonia", "awaiting" => "argument", "question" => "Number of civs? ", "command" => "move" }

    lose { deliver_line("moving", prompt: { type: "argument", text: "Number of civs? ", command: "move" }) }
    sessions.replace([ question ])
    reconnect

    expect(page).to have_css("#empire-open-question", text: "Number of civs?")
    expect(page).to have_button("Answer")
    expect(transcript_lines.first(2)).to eq(%w[before moving])

    expect(page).to have_css("#empire-prompt[data-prompt-type='argument']", visible: :all)
    lose do
      EmpireOutputBroadcast.answer(game: "alpha", country: "Freedonia", question: "Number of civs? ", line: "5")
      deliver(kind: "batch", lines: [], prompt: { type: "command", minutes: 0, btus: 37 })
    end
    sessions.replace([ question.merge("awaiting" => "command", "question" => nil, "btus" => 37) ])
    reconnect

    expect(page).to have_button("Send")
    expect(page).to have_css("#command-btus", text: "37 BTU")
    expect(page).to have_no_css("#empire-open-question")
    expect(transcript_lines).to eq([ "before", "moving", "Number of civs? 5" ])
  end

  def count_fetches
    page.execute_script("window.fetches = 0; const real = window.fetch; " \
                        "window.fetch = (...args) => real(...args).finally(() => { if (String(args[0]).includes('play/transcript')) window.fetches += 1 })")
  end

  def wait_for_fetch
    Timeout.timeout(10) { sleep 0.1 until page.evaluate_script("window.fetches") >= 1 }
    sleep 0.2
  end

  # R-139
  it "brings the panes up to date when their updates were sent while the connection was dead" do
    game.update!(turn: 7)
    open_play_page
    expect(page).to have_css("#game-clock dd", text: "7")
    expect(page).to have_css("#warnings-pane", text: "(none)")

    lose do
      game.update!(turn: 8, next_update_at: 10.minutes.from_now)
      EmpireOutputBroadcast.clock(game: "alpha", country: "Freedonia")
      country.update!(starvation_output: "2,0 will starve 10 people\n", starvation_turn: 8)
      EmpireOutputBroadcast.warnings(game: "alpha", country: "Freedonia")
      CommandJournal.record(game: game, country: country, sequence: 1, issued_at: Time.current, command: "budget",
                            output: [ { "kind" => "data", "runs" => [ { "text" => "Budget text" } ] } ])
      country.update!(broke_sanctuary_at: Time.current)
      sender = FactoryBot.create(:country, game: game, number: 2, name: "Sylvania")
      Message.create!(game: game, sender: sender, kind: :direct, body: "hi").deliveries.create!(recipient: country)
    end
    expect(page).to have_css("#warnings-pane", text: "(none)")
    reconnect

    expect(page).to have_css("#game-clock dd", text: "8")
    expect(page).to have_css("#game-clock [data-countdown-target='label']", text: /\A\d+m \d+s\z/)
    expect(page).to have_css("#warnings-pane", text: "will starve")
    expect(page).to have_css("#budget-pane", text: "Budget text")
    expect(page).to have_css("#checklist-pane .pe-checklist__step--done", text: "budget")
    expect(page).to have_css("#messages-unread-count", text: "1")
    expect(page).to have_css("#command-help-standing[data-sanctuary='false']", visible: :all)
  end

  # R-139
  it "keeps a pane that a broadcast replaced while the fetch was under way" do
    game.update!(turn: 7)
    open_play_page
    count_fetches
    page.execute_script(<<~JS)
      const counted = window.fetch
      window.fetch = async (...args) => {
        const response = await counted(...args)
        if (String(args[0]).includes("play/transcript")) await new Promise((resolve) => { window.release = resolve })
        return response
      }
    JS

    lose { nil }
    reconnect
    wait_for_fetch
    game.update!(turn: 8)
    EmpireOutputBroadcast.clock(game: "alpha", country: "Freedonia")
    expect(page).to have_css("#game-clock dd", text: "8")
    page.execute_script("window.release()")
    settle

    expect(page).to have_css("#game-clock dd", text: "8")
  end

  # R-139
  it "leaves the panes alone when nothing was missed" do
    # With the forgery token on, as in production, every rendering of the
    # checklist's Dismiss form differs.
    ActionController::Base.allow_forgery_protection = true
    game.update!(turn: 9, next_update_at: 10.minutes.from_now)
    CommandJournal.record(game: game, country: country, sequence: 1, issued_at: Time.current, command: "budget",
                          output: [ { "kind" => "data", "runs" => [ { "text" => "Budget text" } ] } ])
    game.update!(turn: 9 + Command::BUDGET_RELOAD_TURNS)
    open_play_page
    expect(page).to have_css("#checklist-pane input[name='authenticity_token']", visible: :all)

    fill_in "command_line", with: "census"
    expect(page).to have_css("#budget-pane button[disabled]", text: /reload/i)
    ids = %w[game-clock warnings-pane budget-pane checklist-pane command-help-standing messages-unread-count]
    page.execute_script("for (const id of arguments[0]) document.getElementById(id).untouched = true", ids)

    count_fetches
    lose { nil }
    reconnect
    wait_for_fetch
    settle

    untouched = page.evaluate_script("arguments[0].filter((id) => document.getElementById(id).untouched)", ids)
    expect(untouched).to eq(ids)
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  # R-138
  it "leaves the page alone when nothing was missed" do
    open_play_page
    sessions.replace([ { "country" => "Freedonia", "awaiting" => "command" } ])
    page.execute_script("document.getElementById('empire-prompt').dataset.untouched = 'yes'")
    fill_in "command_line", with: "census"

    count_fetches
    lose { nil }
    reconnect

    wait_for_fetch
    expect(transcript_lines).to eq([ "before" ])
    expect(page).to have_css("#empire-prompt[data-untouched]", visible: :all)
    expect(page).to have_field("command_line", with: "census")
  end
end
