require "rails_helper"

RSpec.describe "Playing a game", type: :system do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia") }
  let(:stream) { EmpireOutputBroadcast.stream_name(game: "alpha", country: "Freedonia") }

  # Turbo marks its stream source element `connected` once the WebSocket
  # subscription is live. Broadcasting before that point races the browser and
  # the message is simply never delivered.
  def wait_for_subscription
    expect(page).to have_css("turbo-cable-stream-source[connected]", visible: :all)
  end

  before do
    # The gateway is a separate process holding a real Empire connection. What
    # is under test here is the page, so stand in for it.
    allow(EmpireGateway).to receive(:open_session)
      .and_return({ "id" => "sess-1", "phase" => "playing" })
    allow(EmpireGateway).to receive(:send_line)
  end

  it "shows the game and country" do
    sign_in_as(user)
    visit game_play_path(game)

    expect(page).to have_content("alpha")
    expect(page).to have_content("Freedonia")
  end

  it "sends a command, echoes it into the transcript, and clears the field" do
    sign_in_as(user)
    visit game_play_path(game)

    robust_fill_in "Send", with: "census"
    js_click_button "Send"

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
    expect(page).to have_css("#empire-prompt", text: "640 BTU")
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

  # With BLITZ on, a country that cannot afford a command has its BTUs refilled
  # rather than the command refused, so the figure is a limit nobody reaches.
  it "leaves the BTU figure off a blitz, where it would mean nothing" do
    game.update!(blitz: true)
    sign_in_as(user)
    visit game_play_path(game)
    wait_for_subscription

    EmpireOutputBroadcast.deliver(
      game: "alpha", country: "Freedonia",
      payload: { kind: "batch", lines: [], prompt: { type: "command", minutes: 0, btus: 640 } }
    )

    expect(page).to have_css("#empire-prompt")
    expect(page).to have_no_content("640 BTU")
  end
end
