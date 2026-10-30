require "rails_helper"

RSpec.describe "Warnings pane", type: :request do
  include ActionCable::TestHelper

  let(:game) { FactoryBot.create(:game, name: "alpha", turn: 50) }
  let!(:country) { FactoryBot.create(:country, game: game, name: "Freedonia", number: 1) }
  let(:stream) { EmpireOutputBroadcast.stream_name(game: "alpha", country: "Freedonia") }

  def journal(sequence, line, text, turn: game.turn)
    game.update!(turn: turn)
    CommandJournal.record(game: game, country: country, sequence: sequence, issued_at: Time.current.iso8601,
                          command: line, output: [ { kind: "output", runs: [ { text: text } ] } ])
  end

  def pane = ApplicationController.render(partial: "plays/warnings", locals: { country: country })

  # R-100
  it "shows the player's latest budget, however abbreviated, with its turn" do
    journal(1, "budget", "old budget", turn: 48)
    journal(2, "bud", "new <i>budget</i>", turn: 49)
    journal(3, "build", "not a budget", turn: 50)

    expect(pane).to include("new &lt;i&gt;budget&lt;/i&gt;").and include("as of turn 49")
    expect(pane).not_to include("old budget")
    expect(pane).not_to include("not a budget")
  end

  # R-100
  it "leaves starvation out once Empire says the game needs no food" do
    country.update!(starvation_output: "No food is required in this game\n", starvation_turn: 47,
                    starvation_read_at: Time.current)

    expect(pane).not_to include("Starvation")
    expect(pane).not_to include("No food is required")
    expect(pane).to include("Budget")
  end

  # R-100
  it "says budget has not been run when the player never typed it" do
    expect(pane).to include("not run yet")
  end

  # R-100
  it "says (none) until Empire's starvation report names something that will starve" do
    expect(pane).to include("(none)")
    expect(pane).not_to include("Starvation")

    # What `starvation` prints when nothing will starve (src/lib/commands/strv.c).
    country.update!(starvation_output: "Thu Oct 30 12:00:00 2026\n: No sector(s)\n: No ship(s)\n: No unit(s)\n",
                    starvation_turn: 46, starvation_read_at: Time.current)
    expect(pane).to include("(none)")
    expect(pane).not_to include("No sector(s)")

    country.update!(starvation_output: "   0,0    c    100% will starve 30 people. 12 more food needed\n1 sector\n",
                    starvation_turn: 47, starvation_read_at: Time.current)
    expect(pane).to include("will starve 30 people").and include("as of turn 47")
    expect(pane).not_to include("(none)")
  end

  # R-100
  it "turns sector coordinates in both sections into the transcript's coordinate buttons, escaping the rest" do
    country.update!(starvation_output: "   4,2    m    100% will starve 3 people. 1 more food needed <b>",
                    starvation_turn: 50, starvation_read_at: Time.current)
    journal(1, "budget", "Deficit at 6,0")

    html = pane
    expect(html).to include('class="pe-transcript__coord"').twice
    expect(html).to include('data-coordinate-x="4"').and include('data-coordinate-x="6"').and include("&lt;b&gt;")
  end

  # R-100
  it "refreshes the pane over the country's stream when budget is typed" do
    journal(1, "budget", "BUDGET OUTPUT")

    expect(broadcasts(stream).join).to include("warnings-pane").and include("BUDGET OUTPUT")
  end

  # R-100
  it "leaves the pane alone when some other command is typed" do
    journal(1, "census", "x")

    expect(broadcasts(stream).join).not_to include("warnings-pane")
  end
end
