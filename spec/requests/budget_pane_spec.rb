require "rails_helper"

RSpec.describe "Budget pane", type: :request do
  include ActionCable::TestHelper

  let(:game) { FactoryBot.create(:game, name: "alpha", turn: 50) }
  let!(:country) { FactoryBot.create(:country, game: game, name: "Freedonia", number: 1) }
  let(:stream) { EmpireOutputBroadcast.stream_name(game: "alpha", country: "Freedonia") }

  def journal(sequence, line, text, turn: game.turn)
    game.update!(turn: turn)
    CommandJournal.record(game: game, country: country, sequence: sequence, issued_at: Time.current.iso8601,
                          command: line, output: [ { kind: "output", runs: [ { text: text } ] } ])
  end

  def pane = ApplicationController.render(partial: "plays/budget", locals: { country: country })

  # R-121
  it "shows the player's latest budget, however abbreviated, with its turn" do
    journal(1, "budget", "old budget", turn: 48)
    journal(2, "bud", "new <i>budget</i>", turn: 49)
    journal(3, "build", "not a budget", turn: 50)

    expect(pane).to include("new &lt;i&gt;budget&lt;/i&gt;").and include("as of turn 49")
    expect(pane).not_to include("old budget")
    expect(pane).not_to include("not a budget")
  end

  # R-121
  it "says budget has not been run when the player never typed it" do
    expect(pane).to include("not run yet").and include("It costs 1 BTU")
  end

  # R-121
  it "turns sector coordinates into the transcript's coordinate buttons" do
    journal(1, "budget", "Deficit at 6,0")

    expect(pane).to include('class="pe-transcript__coord"').and include('data-coordinate-x="6"')
  end

  # R-121
  it "refreshes the budget pane, and not the warnings pane, over the country's stream when budget is typed" do
    journal(1, "budget", "BUDGET OUTPUT")

    sent = broadcasts(stream).join
    expect(sent).to include("budget-pane").and include("BUDGET OUTPUT")
    expect(sent).not_to include("warnings-pane")
  end

  # R-121
  it "leaves the pane alone when some other command is typed" do
    journal(1, "census", "x")

    expect(broadcasts(stream).join).not_to include("budget-pane")
  end
end
