require "rails_helper"

RSpec.describe "The first-session checklist", type: :system do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha", turn: 5) }
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia") }

  before do
    allow(EmpireGateway).to receive(:open_session)
      .and_return({ "id" => "sess-1", "phase" => "playing", "awaiting" => "command" })
    allow(EmpireGateway).to receive(:send_line)
    allow(EmpireGateway).to receive(:nation).and_return({ "country" => {}, "ships" => [], "planes" => [], "land" => [], "nukes" => [] })
    allow(EmpireGateway).to receive(:sector_map).and_return([])
    allow(EmpireGateway).to receive(:news).and_return([])
  end

  # The panes load after the page does and push the checklist down as they
  # fill; wait for them so a click lands on the button it was aimed at.
  def visit_play_page
    visit game_play_path(game)
    expect(page).to have_css("turbo-frame#nation-pane[complete]", visible: :all)
    expect(page).to have_css("turbo-frame#map-pane[complete]", visible: :all)
  end

  def journal(sequence, line, output: "ok")
    CommandJournal.record(game: game, country: country, sequence: sequence, issued_at: Time.current.iso8601,
                          command: line, output: [ { kind: "output", runs: [ { text: output } ] } ])
  end

  # Enough owned sectors that the sector table runs below the bottom of the
  # map pane, so the player has to scroll to reach its end.
  def owned_cells(count)
    (0...count).map do |i|
      { "x" => (i % 10) * 2 + (i / 10 % 2), "y" => i / 10, "char" => "-", "tier" => "owned",
        "sect" => { "effic" => 0, "mobil" => 0, "civil" => 1, "milit" => 0, "food" => 0, "iron" => 0,
                    "gold" => 0, "oil" => 0, "min" => 0, "fert" => 0, "ocontent" => 0, "uran" => 0 } }
    end
  end

  # R-104
  it "ticks a step live when the player's command is journaled" do
    sign_in_as(user)
    visit_play_page
    expect(page).to have_css("#checklist-pane .pe-checklist__step", count: FirstSessionChecklist::STEPS.size)
    expect(page).to have_no_css(".pe-checklist__step--done")

    journal(1, "exp c 0,0 1 jh")

    expect(page).to have_css(".pe-checklist__step--done", count: 1)
    expect(page).to have_css(".pe-checklist__step--done", text: "explore")
  end

  # R-104
  it "prefills the command field from a step's command name without sending it" do
    sign_in_as(user)
    visit_play_page

    within(".pe-checklist__step", text: "explore") { click_button "explore" }

    expect(page).to have_field("command_line", with: "explore ")
    expect(EmpireGateway).not_to have_received(:send_line)
  end

  # R-104
  it "disappears when dismissed and stays gone after a reload" do
    sign_in_as(user)
    visit_play_page
    within("#checklist-pane") { click_button "Dismiss" }

    expect(page).to have_no_css(".pe-checklist")
    expect(country.reload.checklist_dismissed_at).to be_present

    visit game_play_path(game)
    expect(page).to have_field("command_line")
    expect(page).to have_no_css(".pe-checklist")
  end

  # R-104
  it "disappears once the last step is ticked" do
    sign_in_as(user)
    visit_play_page
    expect(page).to have_css(".pe-checklist")

    country.update_columns(sector_table_viewed_at: Time.current)
    journal(1, "break")
    journal(2, "explore c 0,0 1 jh")
    journal(3, "designate 2,0 m")
    journal(4, "move c 0,0 20 2,0", output: "123 mob left in 0,0")
    journal(5, "budget")

    expect(page).to have_no_css(".pe-checklist")
  end

  # R-104
  it "ticks the sector table step when the player scrolls the map pane down to the table, and has no button" do
    allow(EmpireGateway).to receive(:sector_map).and_return(owned_cells(40))
    sign_in_as(user)
    visit_play_page
    expect(page).to have_css(".pe-sectors tbody tr", count: 40)

    within(".pe-checklist__step", text: "sector table") { expect(page).to have_no_button }
    expect(page).to have_no_css(".pe-checklist__step--done")

    page.execute_script(<<~JS)
      const pane = document.querySelector(".pe-shell__map-body .pe-modal__scroll")
      pane.scrollTop = pane.scrollHeight
    JS

    expect(page).to have_css(".pe-checklist__step--done", text: "sector table")
    expect(country.reload.sector_table_viewed_at).to be_present
  end
end
