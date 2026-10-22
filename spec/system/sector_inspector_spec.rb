require "rails_helper"

RSpec.describe "Sector inspector", type: :system do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:country) do
    FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia",
                                 broke_sanctuary_at: Time.current)
  end

  let(:cells) do
    [
      { "x" => 0, "y" => 0, "char" => "c", "tier" => "owned",
        "sect" => { "effic" => 80, "road" => 10, "mobil" => 55, "civil" => 400, "milit" => 12,
                    "food" => 90, "uw" => 0, "iron" => 7,
                    "min" => 61, "gold" => 12, "fert" => 33, "ocontent" => 48, "uran" => 5 } },
      { "x" => 2, "y" => 0, "char" => "m", "tier" => "owned",
        "sect" => { "effic" => 30, "road" => 0, "mobil" => 9, "civil" => 50, "milit" => 0, "food" => 3 } },
      { "x" => 4, "y" => 0, "char" => "-", "tier" => "sighted", "sect" => nil }
    ]
  end

  before do
    allow(EmpireGateway).to receive(:open_session)
      .and_return({ "id" => "sess-1", "phase" => "playing" })
    allow(EmpireGateway).to receive(:send_line)
    allow(EmpireGateway).to receive(:nation).and_return({ "country" => {}, "ships" => [], "planes" => [], "land" => [], "nukes" => [] })
    allow(EmpireGateway).to receive(:close_session)
    allow(EmpireGateway).to receive(:sector_map).and_return(cells)

    sign_in_as(user)
    visit game_play_path(game)
    expect(page).to have_css("td[data-x='0'][data-y='0']")
  end

  def cell(x, y)
    page.find("td[data-x='#{x}'][data-y='#{y}']")
  end

  # R-95
  it "selects a clicked owned sector and shows its figures in a card" do
    cell(0, 0).click

    expect(page).to have_css("td[data-x='0'][data-y='0'].pe-map__cell--selected")
    within("#sector-inspector") do
      expect(page).to have_css("h4", text: /sector 0,0/i)
      expect(page).to have_css("dt", text: "Efficiency")
      expect(page).to have_css("dd", text: "80%")
      expect(page).to have_css("dd", text: "55")
      expect(page).to have_css("dt", text: "Civilians")
      expect(page).to have_css("dd", text: "400")
      expect(page).to have_css("dt", text: "Iron ore")
    end
  end

  # R-95
  it "shows the in-ground resources under the sector table's labels" do
    cell(0, 0).click

    within("#sector-inspector") do
      { "Ore" => "61", "Gold" => "12", "Fert" => "33", "Crude" => "48", "Uran" => "5" }.each do |label, value|
        expect(page).to have_css("dt", text: /\A#{label}\z/)
        expect(page).to have_xpath(".//dt[normalize-space()='#{label}']/following-sibling::dd[1][normalize-space()='#{value}']")
      end
    end
  end

  # R-95
  it "is on the page beside the map from the start, with a placeholder and no Close button" do
    expect(page).to have_css("#sector-inspector", text: "Click one of your sectors to see it here.")
    expect(page).to have_no_css("#sector-inspector button", text: "Close")
    expect(page).to have_no_css("#sector-inspector h4")
    inspector = page.evaluate_script("document.querySelector('#sector-inspector').getBoundingClientRect().left")
    map = page.evaluate_script("document.querySelector('table.pe-map').getBoundingClientRect().right")
    expect(inspector).to be >= map
  end

  # R-95
  it "moves the selection and the card to the next clicked sector" do
    cell(0, 0).click
    cell(2, 0).click

    expect(page).to have_css(".pe-map__cell--selected", count: 1)
    expect(page).to have_css("td[data-x='2'][data-y='0'].pe-map__cell--selected")
    expect(page).to have_css("#sector-inspector h4", text: /sector 2,0/i)
    expect(page).to have_css("#sector-inspector dd", text: "30%")
  end

  # R-95
  it "selects a sector that is not the player's and shows the placeholder for it" do
    cell(0, 0).click
    expect(page).to have_css("#sector-inspector h4", text: /sector 0,0/i)
    cell(4, 0).click

    expect(page).to have_css("td[data-x='4'][data-y='0'].pe-map__cell--selected")
    expect(page).to have_no_css("#sector-inspector h4")
    expect(page).to have_css("#sector-inspector", text: "Click one of your sectors to see it here.")
  end

  def wait_for_map_argument_type(type)
    js = <<~JS
      window.Stimulus.getControllerForElementAndIdentifier(
        document.querySelector('[data-controller~="map-interaction"]'), "map-interaction"
      ).currentArgType
    JS
    Timeout.timeout(Capybara.default_max_wait_time) do
      sleep 0.05 until page.evaluate_script(js) == type
    end
  end

  # R-95
  it "leaves the panel and the selection alone when a click fills a sector into the command" do
    cell(0, 0).click
    expect(page).to have_css("#sector-inspector h4", text: /sector 0,0/i)

    fill_in "command_line", with: "census "
    wait_for_map_argument_type("SECTS")
    cell(2, 0).click

    expect(page).to have_field("command_line", with: /2,0/)
    expect(page).to have_css("#sector-inspector h4", text: /sector 0,0/i)
    expect(page).to have_css("td[data-x='0'][data-y='0'].pe-map__cell--selected")
    expect(page).to have_no_css("td[data-x='2'][data-y='0'].pe-map__cell--selected")
  end

  # R-95
  it "selects a clicked sector once the command is not waiting for a sector" do
    fill_in "command_line", with: "census "
    wait_for_map_argument_type("SECTS")
    cell(2, 0).click
    expect(page).to have_field("command_line", with: /2,0/)
    expect(page).to have_no_css("#sector-inspector h4")

    fill_in "command_line", with: ""
    wait_for_map_argument_type(nil)
    cell(2, 0).click

    expect(page).to have_css("#sector-inspector h4", text: /sector 2,0/i)
  end

  # R-95
  it "fills the command field from a card button without sending it" do
    cell(0, 0).click
    click_button "Designate"

    expect(page).to have_field("command_line", with: "designate 0,0 ")
    expect(page).to have_css("#command_line:focus")
    # A submit would reach the gateway after the request round trip; give it
    # time to, so the absence below can fail.
    sleep 0.5
    expect(EmpireGateway).not_to have_received(:send_line)
  end

  # R-95
  it "shows the commodities the sector holds when Move is pressed, and fills nothing" do
    cell(0, 0).click
    click_button "Move"

    within("#inspector-move-choices") do
      expect(page).to have_button("civilians (c)")
      expect(page).to have_button("military (m)")
      expect(page).to have_button("food (f)")
      expect(page).to have_no_button("uncompensated workers (u)")
      expect(page).to have_no_button("shells (s)")
    end
    expect(page).to have_field("command_line", with: "")
    sleep 0.5
    expect(EmpireGateway).not_to have_received(:send_line)
  end

  # R-95
  it "fills move <letter> x,y from a picked commodity, closes the row and sends nothing" do
    cell(2, 0).click
    click_button "Move"
    within("#inspector-move-choices") { expect(page).to have_no_button("military (m)") }
    click_button "food (f)"

    expect(page).to have_field("command_line", with: "move f 2,0 ")
    expect(page).to have_no_css("#inspector-move-choices", visible: :visible)
    sleep 0.5
    expect(EmpireGateway).not_to have_received(:send_line)
  end

  # R-95
  it "offers the build kinds when Build is pressed and fills build <letter> x,y from a pick" do
    cell(0, 0).click
    click_button "Build"

    within("#inspector-build-choices") do
      %w[ship land\ unit plane bridge\ span nuke tower].each { |kind| expect(page).to have_button(kind) }
    end
    expect(page).to have_field("command_line", with: "")
    click_button "plane"

    expect(page).to have_field("command_line", with: "build p 0,0 ")
    expect(page).to have_no_css("#inspector-build-choices", visible: :visible)
    sleep 0.5
    expect(EmpireGateway).not_to have_received(:send_line)
  end

  # R-95
  it "closes the choice row on a second press of Move and on Escape, and disables the choices while a question is open" do
    cell(0, 0).click
    click_button "Move"
    expect(page).to have_css("#inspector-move-choices", visible: :visible)
    click_button "Move"
    expect(page).to have_no_css("#inspector-move-choices", visible: :visible)

    click_button "Build"
    expect(page).to have_css("#inspector-build-choices", visible: :visible)
    page.find("#inspector-build-choices button", text: /ship/i).send_keys(:escape)
    expect(page).to have_no_css("#inspector-build-choices", visible: :visible)
    expect(page).to have_css("#sector-inspector h4")

    click_button "Move"
    page.execute_script(
      "document.querySelector('[data-controller~=\"command\"]').dispatchEvent(" \
      "new CustomEvent('command:asking', { detail: { asking: true }, bubbles: true }))"
    )
    expect(page).to have_button("Move", disabled: true)
    expect(page).to have_button("Build", disabled: true)
    expect(page).to have_no_css("#inspector-move-choices", visible: :visible)
  end

  # R-95
  it "disables the card's buttons while the server is asking a question" do
    cell(0, 0).click
    page.execute_script(
      "document.querySelector('[data-controller~=\"command\"]').dispatchEvent(" \
      "new CustomEvent('command:asking', { detail: { asking: true }, bubbles: true }))"
    )

    expect(page).to have_button("Designate", disabled: true)

    page.execute_script(
      "document.querySelector('[data-controller~=\"command\"]').dispatchEvent(" \
      "new CustomEvent('command:asking', { detail: { asking: false }, bubbles: true }))"
    )
    expect(page).to have_button("Designate", disabled: false)
  end

  # R-95
  it "selects the same sector from a coordinate link in the transcript" do
    html = ApplicationController.helpers.empire_output({ kind: "batch", lines: [ { runs: [ { text: "Sector 2,0 sighted" } ] } ] })
    page.execute_script("document.querySelector('#empire-transcript').insertAdjacentHTML('beforeend', arguments[0])", html)

    page.find("#empire-transcript button.pe-transcript__coord", text: "2,0").click

    expect(page).to have_css("td[data-x='2'][data-y='0'].pe-map__cell--selected")
    expect(page).to have_css("#sector-inspector h4", text: /sector 2,0/i)
  end

  # R-95
  it "keeps the selection and refreshes the card when the map reloads" do
    cell(0, 0).click
    expect(page).to have_css("#sector-inspector dd", text: "80%")

    changed = cells.deep_dup
    changed[0]["sect"]["effic"] = 95
    allow(EmpireGateway).to receive(:sector_map).and_return(changed)
    page.execute_script("document.querySelector('turbo-frame#map-pane').src = '#{game_map_path(game)}'")

    expect(page).to have_css("#sector-inspector dd", text: "95%")
    expect(page).to have_css("td[data-x='0'][data-y='0'].pe-map__cell--selected")
  end

  # R-95
  it "keeps the sector on show when Escape is pressed in the panel with no choice row open" do
    cell(2, 0).click
    page.find("#sector-inspector button", text: /census/i).send_keys(:escape)

    expect(page).to have_css("#sector-inspector h4", text: /sector 2,0/i)
    expect(page).to have_css(".pe-map__cell--selected", count: 1)
  end

  describe "with the map opened as a modal" do
    before do
      within(".pe-shell__map") { click_button "Open" }
      expect(page).to have_css("dialog[aria-label='World map']:modal")
    end

    # R-95
    it "shows the panel above the map and still fills the command field from a button" do
      cell(0, 0).click

      expect(page).to have_css("#sector-inspector h4", text: /sector 0,0/i)
      on_top = page.evaluate_script(<<~JS)
        (() => {
          const card = document.querySelector("#sector-inspector")
          const r = card.getBoundingClientRect()
          const hit = document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2)
          return card.contains(hit)
        })()
      JS
      expect(on_top).to be(true)

      click_button "Designate"
      expect(page).to have_field("command_line", with: "designate 0,0 ", visible: :all)
    end

    # R-95
    it "leaves the dialog to close on Escape inside the panel when no choice row is open" do
      cell(2, 0).click
      page.find("#sector-inspector button", text: /census/i).send_keys(:escape)

      expect(page).to have_no_css("dialog[aria-label='World map']:modal")
    end
  end
end
