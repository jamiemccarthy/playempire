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

  let(:nation) { { "country" => {}, "ships" => [], "planes" => [], "land" => [], "nukes" => [] } }

  before do
    allow(EmpireGateway).to receive(:open_session)
      .and_return({ "id" => "sess-1", "phase" => "playing" })
    allow(EmpireGateway).to receive(:send_line)
    allow(EmpireGateway).to receive(:nation).and_return(nation)
    allow(EmpireGateway).to receive(:close_session)
    allow(EmpireGateway).to receive(:sector_map).and_return(cells)

    sign_in_as(user)
    visit game_play_path(game)
    expect(page).to have_css("td[data-x='0'][data-y='0']")
    # Each pane's frame-load handler redraws the panel (onFrameLoad,
    # onNationLoad), so an example that reads the panel races any load still
    # to come. Wait for both to finish first.
    expect(page).to have_css("turbo-frame#map-pane[complete]", visible: :all)
    expect(page).to have_css("turbo-frame#nation-pane[complete]", visible: :all)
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
      expect(page).to have_css("dt[title='Efficiency']", text: "Eff")
      expect(page).to have_css("dd", text: "80%")
      expect(page).to have_css("dd", text: "55")
      expect(page).to have_css("dt[title='Civilians']", text: "Civ")
      expect(page).to have_css("dd", text: "400")
      expect(page).to have_css("dt[title='Iron ore']", text: "Iron")
    end
  end

  # R-95
  it "shows a designation that takes effect at the next update beside the current one" do
    pending = cells + [ { "x" => 4, "y" => 2, "char" => "-", "new_char" => "h", "tier" => "owned",
                          "sect" => { "effic" => 40, "mobil" => 10 } } ]
    allow(EmpireGateway).to receive(:sector_map).and_return(pending)
    page.execute_script("document.querySelector('turbo-frame#map-pane').src = '#{game_map_path(game)}'")
    cell(4, 2).click

    expect(page).to have_css("#sector-inspector dd", text: "- → h")
    expect(page).to have_css("#sector-inspector dt[title*='becomes h at the next update']", text: "Des")
  end

  # R-95
  it "offers only the Designate button, and fits a sector holding every item with no scrolling" do
    # The longest panel: a game with food also lists food and fertility.
    game.update!(settings: game.settings.merge("uses_food" => true))
    full = { "effic" => 100, "mobil" => 127, "civil" => 9999, "milit" => 9999, "uw" => 9999, "food" => 9999,
             "shell" => 9999, "gun" => 9999, "petrol" => 9999, "iron" => 9999, "dust" => 9999, "bar" => 9999,
             "oil" => 9999, "lcm" => 9999, "hcm" => 9999, "rad" => 9999,
             "min" => 100, "gold" => 100, "fert" => 100, "ocontent" => 100, "uran" => 100 }
    allow(EmpireGateway).to receive(:sector_map)
      .and_return([ { "x" => 6, "y" => 0, "char" => "w", "tier" => "owned", "sect" => full } ])
    page.execute_script("document.querySelector('turbo-frame#map-pane').src = '#{game_map_path(game)}'")
    cell(6, 0).click

    within("#sector-inspector") do
      expect(page).to have_css("dt", count: 3 + 14 + 5)
      expect(page.all("button").map { |button| button.text.downcase }).to eq([ "designate" ])
    end
    overflow = page.evaluate_script(<<~JS)
      (() => {
        const card = document.querySelector("#sector-inspector")
        return [card.scrollWidth - card.clientWidth, card.scrollHeight - card.clientHeight]
      })()
    JS
    expect(overflow).to eq([ 0, 0 ])
  end

  # R-129
  it "shows where an owned sector distributes to and its thresholds" do
    distributing = { "x" => 6, "y" => 0, "char" => "m", "tier" => "owned",
                     "sect" => { "effic" => 100, "mobil" => 10, "xloc" => 6, "yloc" => 0, "xdist" => 0, "ydist" => 0,
                                 "f_dist" => 100, "i_dist" => 50 } }
    allow(EmpireGateway).to receive(:sector_map).and_return(cells + [ distributing ])
    page.execute_script("document.querySelector('turbo-frame#map-pane').src = '#{game_map_path(game)}'")
    cell(6, 0).click

    within("#sector-inspector") do
      expect(page).to have_text("Distributes to 0,0")
      thresholds = page.find("[data-inspector-field='threshold-stats']")
      expect(thresholds).to have_xpath(".//dt[@title='Iron ore threshold'][normalize-space()='Iron']/following-sibling::dd[1][normalize-space()='50']")
      expect(thresholds).to have_xpath(".//dt[@title='Food threshold'][normalize-space()='Food']/following-sibling::dd[1][normalize-space()='100']")
    end

    cell(0, 0).click
    expect(page).to have_css("#sector-inspector h4", text: /sector 0,0/i)
    expect(page).to have_no_text("Distributes to")
    expect(page).to have_no_css("#sector-inspector [data-inspector-field='thresholds']")
  end

  # R-95
  it "shows the in-ground resources under the sector table's labels" do
    cell(0, 0).click

    within("#sector-inspector") do
      { "Ore" => "61", "Gold" => "12", "Crude" => "48", "Uran" => "5" }.each do |label, value|
        expect(page).to have_css("dt", text: /\A#{label}\z/)
        expect(page).to have_xpath(".//dt[normalize-space()='#{label}']/following-sibling::dd[1][normalize-space()='#{value}']")
      end
    end
  end

  # R-95
  it "lists the figures in the hover's order, leaving out food and fertility in a game without food" do
    cell(0, 0).click

    labels = page.all("#sector-inspector [data-inspector-field='stats'] dt").map(&:text)
    expect(labels).to eq(%w[Des Eff Mob Civ Mil Uw Iron Ore Gold Crude Uran])
  end

  # R-95
  it "is on the page beside the map from the start, blank, with no Close button" do
    expect(page.find("#sector-inspector").text.strip).to eq("")
    expect(page).to have_no_css("#sector-inspector button", text: "Close")
    expect(page).to have_no_css("#sector-inspector h4")
    inspector = page.evaluate_script("document.querySelector('#sector-inspector').getBoundingClientRect().left")
    map = page.evaluate_script("document.querySelector('table.pe-map').getBoundingClientRect().right")
    expect(inspector).to be >= map
  end

  # R-95
  it "keeps the panel's bottom edge inside the map pane" do
    bottoms = page.evaluate_script(<<~JS)
      (() => {
        const pane = document.querySelector(".pe-shell__map-body").getBoundingClientRect()
        const card = document.querySelector("#sector-inspector").getBoundingClientRect()
        return [card.bottom, pane.bottom]
      })()
    JS
    expect(bottoms[0]).to be <= bottoms[1]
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
  it "shows a sector in sight that is not the player's as only its coordinates and In sight" do
    cell(0, 0).click
    expect(page).to have_css("#sector-inspector h4", text: /sector 0,0/i)
    cell(4, 0).click

    expect(page).to have_css("td[data-x='4'][data-y='0'].pe-map__cell--selected")
    expect(page).to have_css("#sector-inspector h4", text: /sector 4,0/i)
    within("#sector-inspector") do
      expect(page).to have_text("In sight")
      expect(page).to have_no_css("dt")
      expect(page).to have_no_button
    end
  end

  # R-95
  it "shows a sector out of sight as only its coordinates" do
    # A second row, so the grid has a sector nobody has reported (2,2).
    allow(EmpireGateway).to receive(:sector_map).and_return(cells + [ { "x" => 4, "y" => 2, "char" => "-", "tier" => "sighted", "sect" => nil } ])
    page.execute_script("document.querySelector('turbo-frame#map-pane').src = '#{game_map_path(game)}'")
    cell(2, 2).click

    expect(page).to have_css("#sector-inspector h4", text: /sector 2,2/i)
    expect(page.find("#sector-inspector").text.strip).to match(/\Asector 2,2\z/i)
  end

  # R-95
  it "does nothing for a click between two sectors, where x + y is odd" do
    cell(0, 0).click
    expect(page).to have_css("#sector-inspector h4", text: /sector 0,0/i)

    gap = page.all("table.pe-map tr").first.all("td")[1]
    expect(gap[:class]).to include("pe-map__cell--gap")
    expect(gap.evaluate_script("getComputedStyle(this).cursor")).to eq("default")
    gap.hover
    gap.click

    expect(page).to have_css("td[data-x='0'][data-y='0'].pe-map__cell--selected")
    expect(page).to have_css("#sector-inspector h4", text: /sector 0,0/i)
    expect(page).to have_no_css(".pe-map__tooltip:not([hidden])")
    expect(page).to have_no_css("td[data-x='1']")
  end

  # R-95
  it "clears the selection when the selected sector is clicked again" do
    cell(0, 0).click
    expect(page).to have_css("#sector-inspector h4", text: /sector 0,0/i)
    cell(0, 0).click

    expect(page).to have_no_css(".pe-map__cell--selected")
    expect(page).to have_no_css("#sector-inspector h4")
  end

  # R-95
  it "boxes the selected cell in the inspector's dotted line, keeping a layer's fill" do
    click_button "Efficiency"
    fill = cell(0, 0).evaluate_script("getComputedStyle(this).backgroundColor")
    cell(0, 0).click
    expect(page).to have_css("td[data-x='0'][data-y='0'].pe-map__cell--selected")

    styles = page.evaluate_script(<<~JS)
      (() => {
        const cell = getComputedStyle(document.querySelector(".pe-map__cell--selected"))
        const card = getComputedStyle(document.querySelector("#sector-inspector"))
        return [cell.outlineStyle, card.borderTopStyle, cell.backgroundColor, cell.textDecorationLine]
      })()
    JS
    expect(styles).to eq([ "dotted", "dotted", fill, "none" ])
  end

  # R-95
  it "spells out the designation under its letter, inside the panel" do
    cell(2, 0).click
    expect(page).to have_css("#sector-inspector .pe-inspector__des-name", text: "(mine)")

    # The widest it gets: a twelve-character name, waiting for the update.
    widest = [ { "x" => 6, "y" => 0, "char" => "-", "new_char" => "@", "tier" => "owned",
                 "sect" => { "effic" => 40, "mobil" => 10 } } ]
    allow(EmpireGateway).to receive(:sector_map).and_return(widest)
    page.execute_script("document.querySelector('turbo-frame#map-pane').src = '#{game_map_path(game)}'")
    cell(6, 0).click

    expect(page).to have_css("#sector-inspector .pe-inspector__des-name", text: "(→ bridge tower)")
    inside = page.evaluate_script(<<~JS)
      (() => {
        const name = document.querySelector(".pe-inspector__des-name").getBoundingClientRect()
        const list = document.querySelector(".pe-inspector__stats").getBoundingClientRect()
        const eff = document.querySelectorAll(".pe-inspector__stats dt")[1].getBoundingClientRect()
        return name.left >= list.left && name.right <= eff.left
      })()
    JS
    expect(inside).to be(true)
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
  it "keeps the sector on show when Escape is pressed in the panel" do
    cell(2, 0).click
    page.find("#sector-inspector button", text: /designate/i).send_keys(:escape)

    expect(page).to have_css("#sector-inspector h4", text: /sector 2,0/i)
    expect(page).to have_css(".pe-map__cell--selected", count: 1)
  end

  describe "with the player's ships in the sector" do
    def ship(uid, type_name, x, fleet: "", name: "", **fields)
      { "uid" => uid, "type" => 0, "type_name" => type_name, "type_flags" => [], "type_frnge" => 0, "name" => name,
        "fleet" => fleet, "xloc" => x, "yloc" => 0, "effic" => 100, "mobil" => 90, "tech" => 40, "off" => 0,
        "mission" => "none", "rflags" => [], "rpath" => "" }.merge(fields.transform_keys(&:to_s))
    end

    # At 4,0, a sea sector in sight but not the player's: a destroyer carrying a
    # plane and a cargo ship in fleet a, and a frigate in no fleet. At 0,0, the
    # owned capital: enough ships that the list has to scroll.
    let(:nation) do
      {
        "country" => {},
        "ships" => [
          ship(3, "dd   destroyer", 4, fleet: "a", name: "Ariadne", mobil: 71, food: 12),
          ship(5, "cs   cargo ship", 4, fleet: "a"),
          ship(8, "frg  frigate", 4)
        ] + (20..59).map { |uid| ship(uid, "fb   fishing boat", 0) },
        "planes" => [ { "uid" => 11, "type" => 0, "type_name" => "f1   Sopwith Camel", "type_flags" => [ "intercept" ],
                        "ship" => 3, "xloc" => 4, "yloc" => 0, "effic" => 100, "mobil" => 30 } ],
        "land" => [], "nukes" => []
      }
    end

    before do
      expect(page).to have_css("#nation-pane [data-sector-units]", visible: :all)
    end

    # R-95
    it "lists them by fleet, then those in no fleet, even in a sector the player doesn't own" do
      cell(4, 0).click

      within("#sector-inspector") do
        expect(page).to have_text("In sight")
        expect(page.all("summary").map(&:text)).to eq([ "Fleet a", "No fleet" ])
        expect(page.all(".pe-inspector__unit-title").map(&:text)).to eq([ "#3 destroyer \"Ariadne\"", "#5 cargo ship", "#8 frigate" ])
        destroyer = page.find(".pe-inspector__unit", text: "Ariadne")
        expect(destroyer).to have_xpath(".//dt[normalize-space()='Mob']/following-sibling::dd[1][normalize-space()='71']")
        expect(destroyer).to have_xpath(".//dt[normalize-space()='Food']/following-sibling::dd[1][normalize-space()='12']")
        expect(destroyer).to have_css(".pe-inspector__unit-note", text: "Planes aboard: #11 Sopwith Camel")
        expect(page).to have_no_button
      end
    end

    # R-95
    it "scrolls a long list of ships with the rest of the panel, not in a box of its own" do
      cell(0, 0).click
      expect(page).to have_css("#sector-inspector .pe-inspector__unit-title", text: "#59 fishing boat")

      overflow = page.evaluate_script(<<~JS)
        (() => {
          const card = document.querySelector("#sector-inspector")
          const list = card.querySelector(".pe-inspector__units")
          return [card.scrollHeight > card.clientHeight, list.scrollHeight > list.clientHeight]
        })()
      JS
      expect(overflow).to eq([ true, false ])
    end

    # R-95
    it "folds a fleet's ships away under its title, and keeps it folded when the panel is redrawn" do
      cell(4, 0).click
      within("#sector-inspector") do
        find("summary", text: "Fleet a").click
        expect(page).to have_no_css(".pe-inspector__unit-title", text: "Ariadne")
        expect(page).to have_css(".pe-inspector__unit-title", text: "#8 frigate")
      end

      cell(2, 0).click
      cell(4, 0).click
      within("#sector-inspector") do
        expect(page).to have_css("summary", text: "Fleet a")
        expect(page).to have_no_css(".pe-inspector__unit-title", text: "Ariadne")
        find("summary", text: "Fleet a").click
        expect(page).to have_css(".pe-inspector__unit-title", text: "#3 destroyer \"Ariadne\"")
      end
    end

    # R-95
    it "lists no ships in a sector that has none" do
      cell(2, 0).click

      expect(page).to have_css("#sector-inspector h4", text: /sector 2,0/i)
      expect(page).to have_no_css("#sector-inspector .pe-inspector__unit")
    end
  end

  describe "with the map opened as a modal" do
    before do
      within(".pe-shell__map") { click_button "Open the map full-size" }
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
    it "leaves the dialog to close on Escape inside the panel" do
      cell(2, 0).click
      page.find("#sector-inspector button", text: /designate/i).send_keys(:escape)

      expect(page).to have_no_css("dialog[aria-label='World map']:modal")
    end
  end
end
