require "rails_helper"

RSpec.describe "Sector table", type: :system do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:country) do
    FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia",
                                 broke_sanctuary_at: Time.current)
  end

  let(:cells) do
    [
      { "x" => 0, "y" => 0, "char" => "m", "tier" => "owned",
        "sect" => { "effic" => 80, "mobil" => 100, "civil" => 400, "milit" => 5, "food" => 20, "iron" => 0,
                    "gold" => 0, "oil" => 0, "min" => 10, "fert" => 0, "ocontent" => 0, "uran" => 0 } },
      { "x" => 2, "y" => 0, "char" => "a", "tier" => "owned",
        "sect" => { "effic" => 20, "mobil" => 10, "civil" => 100, "milit" => 0, "food" => 40, "iron" => 0,
                    "gold" => 0, "oil" => 0, "min" => 0, "fert" => 90, "ocontent" => 0, "uran" => 0 } },
      { "x" => 4, "y" => 0, "char" => "c", "tier" => "owned",
        "sect" => { "effic" => 100, "mobil" => 127, "civil" => 10, "milit" => 0, "food" => 0, "iron" => 0,
                    "gold" => 0, "oil" => 0, "min" => 0, "fert" => 0, "ocontent" => 0, "uran" => 0 } },
      { "x" => 6, "y" => 0, "char" => ".", "tier" => "sighted", "sect" => nil },
      { "x" => 8, "y" => 0, "char" => "a", "tier" => "remembered", "sect" => nil }
    ]
  end

  before do
    allow(EmpireGateway).to receive(:open_session)
      .and_return({ "id" => "sess-1", "phase" => "playing" })
    @gateway_calls = Hash.new(0)
    allow(EmpireGateway).to receive(:send_line) { @gateway_calls[:send_line] += 1 }
    allow(EmpireGateway).to receive(:nation) do
      @gateway_calls[:nation] += 1
      { "country" => { "xcap" => 0, "ycap" => 0 }, "ships" => [], "planes" => [], "land" => [], "nukes" => [] }
    end
    allow(EmpireGateway).to receive(:close_session)
    allow(EmpireGateway).to receive(:sector_map) { (@gateway_calls[:sector_map] += 1) && cells }

    sign_in_as(user)
    visit game_play_path(game)
    expect(page).to have_css(".pe-sectors tbody tr", count: 3)
    expect(page).to have_css("#nation-pane .pe-nation__stats", visible: :all)
  end

  def sectors_in_order
    page.all(".pe-sectors tbody tr td:first-child", visible: :all).map(&:text)
  end

  # R-99
  it "lists only the player's own sectors" do
    expect(sectors_in_order).to eq(%w[0,0 2,0 4,0])
  end

  def headings
    page.all(".pe-sectors thead th", visible: :all).map { |th| th.text(:all).strip }
  end

  # R-99
  it "orders the columns as the sector panel lists them, with no food or fertility in a game without food" do
    expect(headings).to eq(%w[Sect Des Eff Mob Civ Mil Uw Iron Dust Oil Ore Gold Crude Uran])
  end

  # R-99
  it "adds food and fertility in a game that uses food" do
    game.update!(settings: game.settings.merge("uses_food" => true))
    visit game_play_path(game)
    expect(page).to have_css(".pe-sectors tbody tr", count: 3, visible: :all)

    expect(headings).to eq(%w[Sect Des Eff Mob Civ Mil Uw Food Iron Dust Oil Fert Ore Gold Crude Uran])
  end

  # R-99
  it "sorts by a clicked column without contacting Empire" do
    calls_before = @gateway_calls.dup

    click_button "Eff"
    expect(sectors_in_order).to eq(%w[4,0 0,0 2,0])
    click_button "Eff"
    expect(sectors_in_order).to eq(%w[2,0 0,0 4,0])
    click_button "Eff"
    expect(sectors_in_order).to eq(%w[4,0 0,0 2,0])

    expect(@gateway_calls).to eq(calls_before)
  end

  # R-99
  it "selects the sector on the map when its coordinates are clicked" do
    page.find(".pe-sectors button", text: "2,0").click
    expect(page).to have_css("td[data-x='2'][data-y='0'].pe-map__cell--selected")
  end

  # R-99
  it "leaves the pane where it is when a sector far below the map is clicked in the table" do
    tall = (0..60).map do |y|
      { "x" => y.even? ? 0 : 1, "y" => y, "char" => "m", "tier" => "owned", "sect" => { "effic" => 50, "mobil" => 10 } }
    end
    allow(EmpireGateway).to receive(:sector_map).and_return(tall)
    page.execute_script("document.querySelector('turbo-frame#map-pane').src = '#{game_map_path(game)}'")
    expect(page).to have_css(".pe-sectors tbody tr", count: 61)

    page.execute_script(<<~JS)
      const scroller = document.querySelector(".pe-shell__map-body .pe-modal__scroll")
      scroller.scrollTop = scroller.scrollHeight
    JS
    before = page.evaluate_script("document.querySelector('.pe-shell__map-body .pe-modal__scroll').scrollTop")
    expect(before).to be > 0
    page.find(".pe-sectors button", text: "1,59").click

    expect(page).to have_css("td[data-x='1'][data-y='59'].pe-map__cell--selected")
    expect(page).to have_css("#sector-inspector h4", text: /sector 1,59/i)
    expect(page.evaluate_script("document.querySelector('.pe-shell__map-body .pe-modal__scroll').scrollTop")).to eq(before)
  end

  # R-99
  it "keeps the chosen sort when the map pane refreshes" do
    click_button "Eff"
    click_button "Eff"
    expect(sectors_in_order).to eq(%w[2,0 0,0 4,0])

    page.execute_script("document.querySelector('.pe-sectors').dataset.stale = 'true'")
    page.execute_script("document.querySelector('#map-pane').reload()")
    expect(page).to have_css(".pe-sectors")
    expect(page).to have_no_css(".pe-sectors[data-stale]")

    expect(sectors_in_order).to eq(%w[2,0 0,0 4,0])
  end
end
