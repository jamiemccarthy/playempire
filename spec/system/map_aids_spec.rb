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

  # How the map draws a marker doesn't depend on how Empire prints a unit, so
  # these are written by hand; nations_spec.rb records which real unit types
  # the Nation pane counts as military. One marker of each style: at 2,0 a
  # full-strength destroyer (solid red) and an unfinished recon plane (hollow
  # blue); at 0,0 a full-strength fishing boat (solid blue), and a supply unit
  # with a half-built infantry unit (hollow red: any military, any unfinished).
  def unit(uid, name, type_name, flags, x, effic, frnge: nil)
    { "uid" => uid, "name" => name, "type_name" => type_name, "type_flags" => flags,
      "xloc" => x, "yloc" => 0, "effic" => effic, "mobil" => 30 }.merge(frnge ? { "type_frnge" => frnge } : {})
  end

  let(:nation) do
    {
      "country" => { "xcap" => 300, "ycap" => 0 },
      "ships" => [
        unit(1, "Ariadne", "dd   destroyer", %w[dchrg], 2, 100, frnge: 3),
        unit(4, "Nellie", "fb   fishing boat", %w[fish canal], 0, 100, frnge: 0)
      ],
      "planes" => [
        unit(2, "Scout", "re   recon", %w[spy], 2, 10)
      ],
      "land" => [
        unit(3, "Depot", "sup  supply", %w[supply light], 0, 100),
        unit(5, "Rifles", "inf  infantry", [], 0, 50)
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
        .to eq(%w[None Efficiency Mobility Civilians Military Food Distribution])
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

  # R-129
  describe "the Distribution layer" do
    # 2,0 distributes to 0,0 along gh; 300,0 distributes to 0,0 with no owned path.
    let(:routes) do
      [ { "x" => 2, "y" => 0, "dist_x" => 0, "dist_y" => 0, "path" => "gh" },
        { "x" => 300, "y" => 0, "dist_x" => 0, "dist_y" => 0, "path" => nil } ]
    end

    before do
      @distribution_calls = 0
      allow(EmpireGateway).to receive(:distribution) { (@distribution_calls += 1) && routes }
    end

    def overlay_counts
      page.evaluate_script(<<~JS)
        (() => {
          const svg = document.querySelector("svg.pe-map__distribution")
          return svg ? [svg.querySelectorAll("polyline").length, svg.querySelectorAll("polygon").length,
                        svg.querySelectorAll("path.pe-map__route-refused").length] : null
        })()
      JS
    end

    it "draws each distributing sector's route to its center, and a cross where there is none, asking once" do
      within(".pe-map-controls") { click_button "Distribution" }

      expect(page).to have_css("svg.pe-map__distribution polyline", visible: :all)
      expect(overlay_counts).to eq([ 1, 1, 1 ])
      expect(page).to have_no_css("td[data-layer-fill]")
      expect(@distribution_calls).to eq(1)

      within(".pe-map-controls") { click_button "Efficiency" }
      expect(page).to have_no_css("svg.pe-map__distribution", visible: :all)
      expect(@distribution_calls).to eq(1)
    end

    it "keeps its routes over the map when the map reloads, without asking again" do
      within(".pe-map-controls") { click_button "Distribution" }
      expect(page).to have_css("svg.pe-map__distribution polyline", visible: :all)

      page.execute_script("document.querySelector('turbo-frame#map-pane').reload()")
      expect(page).to have_css("svg.pe-map__distribution polyline", visible: :all)
      expect(@distribution_calls).to eq(1)
    end

    it "is kept in the browser across a page load, and asks for the routes again" do
      within(".pe-map-controls") { click_button "Distribution" }
      expect(page).to have_css("svg.pe-map__distribution polyline", visible: :all)
      visit game_play_path(game)

      expect(page).to have_css(".pe-map-controls__layer[aria-pressed='true'][aria-label='Distribution']")
      expect(page).to have_css("svg.pe-map__distribution polyline", visible: :all)
      expect(@distribution_calls).to eq(2)
    end
  end

  # R-97
  describe "units on the map" do
    def marker_style(x, y, kind)
      page.evaluate_script(<<~JS)
        (function () {
          var style = getComputedStyle(document.querySelector("td[data-x='#{x}'][data-y='#{y}'] .pe-map__unit--#{kind}"));
          return { border: style.borderTopColor, fill: style.backgroundColor, outline: style.outlineColor,
                   width: parseFloat(style.width), height: parseFloat(style.height) };
        })()
      JS
    end

    it "draws one marker per kind per sector, saying whether its units are military and whether any is below 100%" do
      expect(cell(2, 0)).to have_css(".pe-map__unit--ships[aria-label='ship: Ariadne (military)']", visible: :all)
      expect(cell(2, 0)).to have_css(".pe-map__unit--planes[aria-label='plane: Scout (economic, below 100% efficiency)']", visible: :all)
      expect(cell(0, 0)).to have_css(".pe-map__unit--ships[aria-label='ship: Nellie (economic)']", visible: :all)
      expect(cell(0, 0)).to have_css(".pe-map__unit--land[aria-label='land units: Depot, Rifles (military, below 100% efficiency)']",
                                      visible: :all)
      expect(page).to have_css(".pe-map__unit", count: 4, visible: :all)
    end

    it "draws military red and economic blue, solid when every unit is at 100% and hollow otherwise" do
      solid_red = marker_style(2, 0, "ships")
      hollow_blue = marker_style(2, 0, "planes")
      solid_blue = marker_style(0, 0, "ships")
      hollow_red = marker_style(0, 0, "land")

      expect(solid_red["border"]).to eq(hollow_red["border"])
      expect(solid_blue["border"]).to eq(hollow_blue["border"])
      expect(solid_red["border"]).not_to eq(solid_blue["border"])

      expect(solid_red["fill"]).to eq(solid_red["border"])
      expect(solid_blue["fill"]).to eq(solid_blue["border"])
      expect(hollow_red["fill"]).not_to eq(hollow_red["border"])
      expect(hollow_blue["fill"]).not_to eq(hollow_blue["border"])
    end

    it "keeps markers edged in dark on a map layer's fill, and large enough to read at the smallest zoom" do
      click_button "Efficiency"
      expect(cell(0, 0)["data-layer-fill"]).to eq("80")
      expect(marker_style(0, 0, "land")["outline"]).to eq(marker_style(0, 0, "land")["fill"])

      zoom = -> { page.evaluate_script("getComputedStyle(document.querySelector('.pe-shell__map-body')).getPropertyValue('--pe-map-zoom')").to_f }
      6.times { click_button "Zoom out" }
      expect(zoom.call).to eq(0.6)
      smallest = marker_style(0, 0, "land")
      expect(smallest["width"]).to be >= 3
      expect(smallest["height"]).to be >= 4
    end

    it "lists a sector's units in the sector's own hover, and gives the markers no hover of their own" do
      cell(2, 0).hover

      expect(page).to have_css(".pe-map__tooltip:not([hidden])", text: /\(2, 0\).*\nAriadne\nScout\z/m)
      expect(cell(2, 0).find(".pe-map__unit--ships", visible: :all)[:title]).to be_blank
      expect(cell(2, 0).find(".pe-map__unit--planes", visible: :all)[:title]).to be_blank
    end

    it "wraps a long line of ships in the hover and keeps the hover on screen" do
      armada = (100..129).map { |uid| unit(uid, "Galleon of the Line #{uid}", "dd   destroyer", %w[dchrg], 300, 100, frnge: 3) }
      allow(EmpireGateway).to receive(:nation) { nation.merge("ships" => nation["ships"] + armada) }
      page.execute_script("document.querySelector('turbo-frame#nation-pane').reload()")
      expect(cell(300, 0)).to have_css(".pe-map__unit--ships[aria-label*='Galleon of the Line 129']", visible: :all)

      cell(300, 0).hover

      expect(page).to have_css(".pe-map__tooltip:not([hidden])", text: "Galleon of the Line 129")
      box = page.evaluate_script(<<~JS)
        (() => {
          const element = document.querySelector(".pe-map__tooltip")
          const tip = element.getBoundingClientRect()
          return [tip.left >= 0, tip.top >= 0, tip.right <= window.innerWidth, tip.bottom <= window.innerHeight,
                  element.scrollWidth <= element.clientWidth]
        })()
      JS
      expect(box).to eq([ true, true, true, true, true ])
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
