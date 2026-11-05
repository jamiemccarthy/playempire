require "rails_helper"

RSpec.describe "Budget pane", type: :system do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha", turn: 40) }
  let!(:country) do
    FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia",
                                 broke_sanctuary_at: Time.current)
  end

  before do
    allow(EmpireGateway).to receive(:open_session)
      .and_return({ "id" => "sess-1", "phase" => "playing" })
    allow(EmpireGateway).to receive(:send_line)
    allow(EmpireGateway).to receive(:nation).and_return({ "country" => {}, "ships" => [], "planes" => [], "land" => [], "nukes" => [] })
    allow(EmpireGateway).to receive(:sector_map).and_return([])
    allow(EmpireGateway).to receive(:close_session)

    CommandJournal.record(game: game, country: country, sequence: 1, issued_at: Time.current.iso8601,
                          command: "budget", output: [ { kind: "output", runs: [ { text: "BUDGET OUTPUT" } ] } ])
    game.update!(turn: 40 + Command::BUDGET_RELOAD_TURNS)
  end

  # R-121
  it "dims Reload while the command field has anything in it, and Reload only fills in the command" do
    sign_in_as(user)
    visit game_play_path(game)

    # Buttons are drawn in capitals, so find this one by what it does.
    reload = "#budget-pane .pe-budget__reload button[data-command-text-param='budget']"
    expect(page).to have_css("#{reload}:not([disabled])", text: /reload \(1 btu\)/i)

    fill_in "command_line", with: "c"
    expect(page).to have_css("#{reload}[disabled]")

    fill_in "command_line", with: ""
    expect(page).to have_css("#{reload}:not([disabled])")

    page.find(reload).click
    expect(page).to have_field("command_line", with: "budget")
    expect(page).to have_css("#{reload}[disabled]")
    expect(EmpireGateway).not_to have_received(:send_line)
  end
end
