require "rails_helper"

RSpec.describe "Warnings pane", type: :request do
  let(:game) { FactoryBot.create(:game, name: "alpha", turn: 50) }
  let!(:country) { FactoryBot.create(:country, game: game, name: "Freedonia", number: 1) }

  def pane = ApplicationController.render(partial: "plays/warnings", locals: { country: country })

  # R-100
  it "says (none) in a game that doesn't use food, where Empire's only reply is that" do
    country.update!(starvation_output: "No food is required in this game\n", starvation_turn: 47,
                    starvation_read_at: Time.current)

    expect(pane).not_to include("Starvation")
    expect(pane).not_to include("No food is required")
    expect(pane).to include("(none)")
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
  it "turns sector coordinates into the transcript's coordinate buttons, escaping the rest" do
    country.update!(starvation_output: "   4,2    m    100% will starve 3 people. 1 more food needed <b>",
                    starvation_turn: 50, starvation_read_at: Time.current)

    html = pane
    expect(html).to include('class="pe-transcript__coord"').and include('data-coordinate-x="4"').and include("&lt;b&gt;")
  end

  # R-100
  it "never shows the budget, which has its own pane" do
    CommandJournal.record(game: game, country: country, sequence: 1, issued_at: Time.current.iso8601,
                          command: "budget", output: [ { kind: "output", runs: [ { text: "BUDGET OUTPUT" } ] } ])

    expect(pane).not_to include("BUDGET OUTPUT")
    expect(pane).not_to include("Budget")
  end
end
