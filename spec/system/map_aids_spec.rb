require "rails_helper"

RSpec.describe "Map layers, units and navigation", type: :system do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha", settings: { "uses_food" => true }) }
  let!(:country) do
    FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia",
                                 broke_sanctuary_at: Time.current)
  end

  # A wide strip, so the map has to scroll, with the capital at the far end.
  let(:cells) do
    wide = (0..150).map do |i|
      { "x" => i * 2, "y" => 0, "char" => "-", "tier" => "sighted", "sect" => nil }
    end
    wide.map! do |cell|
      case cell["x"]
      when 0
        cell.merge("char" => "m", "tier" => "owned",
                   "sect" => { "effic" => 80, "mobil" => 100, "civil" => 400, "milit" => 5, "food" => 20 })
      when 2
        cell.merge("char" => "a", "tier" => "owned",
                   "sect" => { "effic" => 20, "mobil" => 10, "civil" => 100, "milit" => 50, "food" => 40 })
      when 300
        cell.merge("char" => "c", "tier" => "owned",
                   "sect" => { "effic" => 100, "mobil" => 127, "civil" => 10, "food" => 0 })
      else cell
      end
    end
  end

  let(:nation) do
    {
      "country" => { "xcap" => 300, "ycap" => 0 },
      "ships" => [
        { "uid" => 1, "name" => "Ariadne", "type_name" => "destroyer", "xloc" => 2, "yloc" => 0, "effic" => 100, "mobil" => 30 }
      ],
      "planes" => [
        { "uid" => 2, "name" => "", "type_name" => "fighter 1", "xloc" => 2, "yloc" => 0, "effic" => 100, "mobil" => 30 }
      ],
      "land" => [
        { "uid" => 3, "name" => "", "type_name" => "infantry", "xloc" => 0, "yloc" => 0, "effic" => 100, "mobil" => 30 }
      ],
      "nukes" => []
    }
  end

  before do
    allow(EmpireGateway).to receive(:open_session)
      .and_return({ "id" => "sess-1", "phase" => "playing" })
    @gateway_calls = Hash.new(0)
    allow(EmpireGateway).to receive(:send_line) { @gateway_calls[:send_line] += 1 }
    allow(EmpireGateway).to receive(:nation) { (@gateway_calls[:nation] += 1) && nation }
    allow(EmpireGateway).to receive(:close_session)
    allow(EmpireGateway).to receive(:sector_map) { (@gateway_calls[:sector_map] += 1) && cells }

    sign_in_as(user)
    visit game_play_path(game)
    expect(page).to have_css("td[data-x='0'][data-y='0']")
    # The Nation pane loads after the map; its rows hold the unit data.
    expect(page).to have_css("#nation-pane tr[data-unit-kind]", visible: :all)
    expect(page).to have_css(".pe-map__unit", visible: :all)
  end

  def cell(x, y)
    page.find("td[data-x='#{x}'][data-y='#{y}']")
  end

  def gateway_calls
    @gateway_calls.dup
  end

  def scroll_left
    page.evaluate_script(<<~JS)
      (function () {
        var node = document.querySelector("table.pe-map");
        while (node) {
          if (node.scrollWidth > node.clientWidth && getComputedStyle(node).overflowX !== "visible") return node.scrollLeft;
          node = node.parentElement;
        }
        return -1;
      })()
    JS
  end

  def on_screen?(x)
    page.evaluate_script(<<~JS)
      (function () {
        var rect = document.querySelector("td[data-x='#{x}']").getBoundingClientRect();
        return rect.left >= 0 && rect.right <= window.innerWidth;
      })()
    JS
  end

  # R-96
  describe "map layers" do
    def pressed_layers
      page.all(".pe-map-controls__layer[aria-pressed='true']").map { |button| button["aria-label"] }
    end

    it "colours owned sectors by the chosen figure, from the cells' own data" do
      expect(pressed_layers).to eq([ "None" ])
      expect(page).to have_no_css("td[data-layer-fill]")

      click_button "Efficiency"
      expect(pressed_layers).to eq([ "Efficiency" ])
      expect(cell(0, 0)["data-layer-fill"]).to eq("80")
      expect(cell(2, 0)["data-layer-fill"]).to eq("20")
      expect(page).to have_no_css("td[data-x='4'][data-layer-fill]")

      click_button "Civilians"
      expect(cell(0, 0)["data-layer-fill"]).to eq("100")
      expect(cell(2, 0)["data-layer-fill"]).to eq("25")

      click_button "Military"
      expect(cell(0, 0)["data-layer-fill"]).to eq("10")
      expect(cell(2, 0)["data-layer-fill"]).to eq("100")

      click_button "None"
      expect(pressed_layers).to eq([ "None" ])
      expect(page).to have_no_css("td[data-layer-fill]")
    end

    it "names each layer button on hover" do
      expect(page.all(".pe-map-controls__layer").map { |button| button["title"] })
        .to eq(%w[None Efficiency Mobility Civilians Military Food])
    end

    it "offers no Food layer in a game that doesn't use food" do
      game.update!(settings: {})
      visit game_play_path(game)

      within(".pe-map-controls") do
        expect(page).to have_button("Military")
        expect(page).to have_no_button("Food")
      end
    end

    it "keeps the choice in the browser across a reload" do
      within(".pe-map-controls") { click_button "Food" }
      visit game_play_path(game)

      expect(pressed_layers).to eq([ "Food" ])
      expect(page).to have_css("td[data-x='2'][data-y='0'][data-layer-fill='100']")
    end

    it "makes no Empire call when the layer changes" do
      before_calls = gateway_calls
      click_button "Mobility"
      expect(page).to have_css("td[data-x='0'][data-y='0'][data-layer-fill='79']")
      sleep 0.5 # a request the page wrongly sent would be in flight by now

      expect(gateway_calls).to eq(before_calls)
    end
  end

  # R-97
  describe "units on the map" do
    it "draws the player's ships, planes and land units in their sectors" do
      expect(cell(2, 0)).to have_css(".pe-map__unit--ships[aria-label='ship: Ariadne']", visible: :all)
      expect(cell(2, 0)).to have_css(".pe-map__unit--planes[aria-label='plane: fighter 1']", visible: :all)
      expect(cell(0, 0)).to have_css(".pe-map__unit--land[aria-label='land unit: infantry']", visible: :all)
      expect(page).to have_css(".pe-map__unit", count: 3, visible: :all)
    end

    it "leaves the sector's own designation text alone" do
      expect(cell(2, 0).text).to eq("a")
    end

    it "highlights a unit's marker when its row's location is clicked in the Nation pane" do
      find("h4", text: /\ANation/i).click_button("Open")
      within("#nation-pane") { click_button "2,0", match: :first }

      expect(page).to have_css(".pe-map__unit--selected", count: 1, visible: :all)
      expect(cell(2, 0)).to have_css(".pe-map__unit--selected", visible: :all)
    end
  end

  # R-98
  it "keeps the controls in view above the map as the pane scrolls, with the zoom buttons the layer buttons' size" do
    tall = (0..60).map { |y| { "x" => y.even? ? 0 : 1, "y" => y, "char" => ".", "tier" => "sighted", "sect" => nil } }
    allow(EmpireGateway).to receive(:sector_map).and_return(tall)
    page.execute_script("document.querySelector('turbo-frame#map-pane').src = '#{game_map_path(game)}'")
    expect(page).to have_css("td[data-x='1'][data-y='59']")

    controls_top = -> { page.evaluate_script("document.querySelector('.pe-map-controls').getBoundingClientRect().top") }
    top = controls_top.call
    page.execute_script(<<~JS)
      const scroller = document.querySelector(".pe-shell__map-body .pe-modal__scroll")
      scroller.scrollTop = scroller.scrollHeight
    JS
    expect(page.evaluate_script("document.querySelector('.pe-shell__map-body .pe-modal__scroll').scrollTop")).to be > 0
    expect(controls_top.call).to eq(top)

    sizes = page.evaluate_script(<<~JS)
      [".pe-map-controls__layer", ".pe-map-controls__zoom"].map(selector => {
        const box = document.querySelector(selector).getBoundingClientRect()
        return [box.width, box.height]
      })
    JS
    expect(sizes.uniq.size).to eq(1)
  end

  # R-98
  describe "map navigation" do
    def zoom
      page.evaluate_script("getComputedStyle(document.querySelector('.pe-shell__map-body')).getPropertyValue('--pe-map-zoom')").to_f
    end

    it "zooms in and out" do
      expect(zoom).to eq(1.0).or eq(0.0)
      width = cell(0, 0).native.size.width
      click_button "Zoom in"
      expect(zoom).to be > 1
      expect(cell(0, 0).native.size.width).to be > width
      click_button "Zoom out"
      click_button "Zoom out"
      expect(zoom).to be < 1
    end

    it "shows a pointer over the map, no key and no pan arrows, and labelled zoom buttons" do
      expect(page.evaluate_script("getComputedStyle(document.querySelector('td.pe-map__cell')).cursor")).to eq("pointer")
      expect(page.evaluate_script("getComputedStyle(document.querySelector('table.pe-map')).userSelect")).to eq("none")
      expect(page).to have_no_text("In sight")
      expect(page).to have_no_button("Pan right")
      expect(page).to have_no_button("Pan up")
      expect(page).to have_button("Zoom in")
      expect(page).to have_button("Zoom out")
    end

    it "shows the capital" do
      expect(on_screen?(300)).to be(false)

      click_button "Show capital"

      expect(on_screen?(300)).to be(true)
    end

    it "makes no Empire call when the view changes" do
      before_calls = gateway_calls
      click_button "Zoom in"
      click_button "Show capital"
      expect(page).to have_css("td[data-x='300']")
      sleep 0.5 # a request the page wrongly sent would be in flight by now

      expect(gateway_calls).to eq(before_calls)
    end
  end
end
