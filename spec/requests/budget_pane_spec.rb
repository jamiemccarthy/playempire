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

    expect(pane).to include("new &lt;i&gt;budget&lt;/i&gt;").and include("turn 49")
    expect(pane).not_to include("old budget")
    expect(pane).not_to include("not a budget")
  end

  # R-121
  it "says the budget is unknown, with a button that fills in the command, when the player never typed it" do
    page = Capybara.string(pane)

    expect(page.find("h4").text.squish).to eq("Budget")
    expect(page.find("#budget-pane p").text.squish).to eq("(unknown - command budget)")
    expect(page).to have_css("button[data-action='command#prefill'][data-command-text-param='budget']", text: "budget")
  end

  # R-121
  it "offers Reload under the turn only once the budget is BUDGET_RELOAD_TURNS turns old, and it only fills in the command" do
    reload = "#budget-pane .pe-shell__pane-body > p.pe-budget__reload " \
             "button[data-action='command#prefill'][data-command-text-param='budget'][data-command-target='emptyOnly']"
    expect(Capybara.string(pane)).to have_no_css(reload)

    journal(1, "budget", "BUDGET OUTPUT", turn: 40)
    game.update!(turn: 40 + Command::BUDGET_RELOAD_TURNS - 1)
    expect(Capybara.string(pane)).to have_no_css(reload)

    game.update!(turn: 40 + Command::BUDGET_RELOAD_TURNS)
    expect(Capybara.string(pane)).to have_css(reload, text: "Reload (1 BTU)")
    expect(Capybara.string(pane)).to have_no_css("form")
  end

  # R-121
  it "offers Reload for a budget whose turn isn't known" do
    journal(1, "budget", "BUDGET OUTPUT", turn: nil)

    expect(Capybara.string(pane)).to have_css("p.pe-budget__reload button", text: "Reload (1 BTU)")
  end

  # R-121
  it "lays budget's rows out for the sidebar, amounts grouped by thousands" do
    journal(1, "budget", <<~TEXT, turn: 49)
      Sector Type                     Production                          Cost
      Sector building                 18 sectors                           152
      Military payroll                415 mil, 0 res                      2075
      Total expenses......................................................2227
      Income from taxes               7973 civs, 2000 uws                +4121
      Total income.......................................................+4121
      Balance forward                                                   791021
      Estimated delta                                                   +1894
      Estimated new treasury............................................792915
    TEXT
    page = Capybara.string(pane)

    expect(page.find("h4").text.squish).to eq("Budget turn 49")
    expect(page.find("tr", text: "Sector building")).to have_css(".pe-budget__detail", text: "18 sectors").and have_css("td", text: "152")
    expect(page.find("tr", text: "Taxes")).to have_css("td", text: "+4,121")
    expect(page.find("tr", text: "Estimated new treasury")).to have_css("td", text: "792,915")
    expect(page).to have_no_css(".pe-transcript__line")
  end

  # R-121
  it "heads the pane with no turn when the budget's turn is unknown" do
    journal(1, "budget", "x", turn: nil)

    expect(Capybara.string(pane).find("h4").text.squish).to eq("Budget")
  end

  # R-121
  it "shows output that isn't budget's usual shape as printed, with coordinate buttons" do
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
