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

  def journal(sequence, line)
    CommandJournal.record(game: game, country: country, sequence: sequence, issued_at: Time.current.iso8601,
                          command: line, output: [ { kind: "output", runs: [ { text: "ok" } ] } ])
  end

  # R-104
  it "ticks a step live when the player's command is journaled" do
    sign_in_as(user)
    visit_play_page
    expect(page).to have_css("#checklist-pane .pe-checklist__step", count: FirstSessionChecklist::STEPS.size)
    expect(page).to have_no_css(".pe-checklist__step--done")

    journal(1, "cen")

    expect(page).to have_css(".pe-checklist__step--done", count: 1)
    expect(page).to have_css(".pe-checklist__step--done", text: "census")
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

    FirstSessionChecklist::STEPS.each_with_index { |step, index| journal(index + 1, step.command) }

    expect(page).to have_no_css(".pe-checklist")
  end
end
