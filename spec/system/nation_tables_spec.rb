require "rails_helper"

RSpec.describe "Nation pane unit tables", type: :system do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:country) do
    FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia",
                                 broke_sanctuary_at: Time.current)
  end

  # Sorting doesn't depend on how Empire prints a ship, so these are written by
  # hand; nations_spec.rb records what Empire really sends for each column.
  def ship(uid, fleet, mobil)
    { "uid" => uid, "xloc" => 0, "yloc" => 0, "type_name" => "fb   fishing boat", "name" => "",
      "type_flags" => [ "fish", "canal" ], "type_frnge" => 0,
      "fleet" => fleet, "effic" => 100, "mobil" => mobil }
  end

  let(:ships) { [ ship(4, "b", 30), ship(7, "", 10), ship(9, "a", 20) ] }

  def plane(uid, wing)
    { "uid" => uid, "xloc" => 0, "yloc" => 0, "type_name" => "f1   Sopwith Camel", "type_flags" => [ "intercept" ],
      "wing" => wing, "effic" => 100, "mobil" => 30, "ship" => nil, "land" => nil }
  end

  def land_unit(uid, army)
    { "uid" => uid, "xloc" => 0, "yloc" => 0, "type_name" => "inf  infantry", "type_flags" => [],
      "army" => army, "effic" => 100, "mobil" => 30, "ship" => nil, "land" => nil }
  end

  let(:planes) { [ plane(12, "c"), plane(3, "") ] }
  let(:land) { [ land_unit(8, ""), land_unit(5, "d") ] }

  before do
    allow(EmpireGateway).to receive(:open_session).and_return({ "id" => "sess-1", "phase" => "playing" })
    @gateway_calls = Hash.new(0)
    allow(EmpireGateway).to receive(:send_line) { @gateway_calls[:send_line] += 1 }
    allow(EmpireGateway).to receive(:nation) do
      @gateway_calls[:nation] += 1
      { "country" => { "xcap" => 0, "ycap" => 0 }, "ships" => ships, "planes" => planes, "land" => land, "nukes" => [] }
    end
    allow(EmpireGateway).to receive(:close_session)
    allow(EmpireGateway).to receive(:sector_map) do
      @gateway_calls[:sector_map] += 1
      [ { "x" => 0, "y" => 0, "char" => "c", "tier" => "owned", "sect" => { "effic" => 100, "mobil" => 0 } } ]
    end

    sign_in_as(user)
    visit game_play_path(game)
    # Both panes load on their own; wait for each so neither lands mid-example.
    expect(page).to have_css("td[data-x='0'][data-y='0']")
    expect(page).to have_css("#nation-pane tr[data-unit-kind='ships']", count: 3, visible: :all)
    find("h4", text: /\ANation/i).click_button("Open")
  end

  def numbers(kind)
    page.all("#nation-pane tr[data-unit-kind='#{kind}'] td:first-child", visible: :all).map(&:text)
  end

  def ship_numbers = numbers("ships")

  def table(title)
    page.find("#nation-pane .pe-nation__roster", text: title, visible: :all)
  end

  # R-127
  it "gives each plane and land unit its number and its wing or army, empty for one in none" do
    expect(table("Planes").all("thead th").map { |th| th.text.strip }).to eq([ "No.", "Name", "Type", "Wing", "Location", "Efficiency", "Mobility" ])
    expect(table("Land units").all("thead th").map { |th| th.text.strip }).to eq([ "No.", "Name", "Type", "Army", "Location", "Efficiency", "Mobility" ])
    expect(table("Planes").all("tbody tr").map { |tr| tr.all("td").values_at(0, 3).map(&:text) }).to eq([ %w[12 c], [ "3", "" ] ])

    within(table("Land units")) { click_button "Army" }
    expect(numbers("land")).to eq(%w[5 8])
  end

  # R-127
  it "sorts the ship table by a clicked heading, keeping the sort when the pane refreshes" do
    calls_before = @gateway_calls.dup

    within(table("Ships")) { click_button "Fleet" }
    expect(ship_numbers).to eq(%w[4 9 7])
    within(table("Ships")) { click_button "Fleet" }
    expect(ship_numbers).to eq(%w[7 9 4])
    within(table("Ships")) { click_button "Mobility" }
    expect(ship_numbers).to eq(%w[4 9 7])
    expect(@gateway_calls).to eq(calls_before)

    page.execute_script("document.querySelector('#nation-pane .pe-nation__table').dataset.stale = 'true'")
    page.execute_script("document.querySelector('#nation-pane').reload()")
    expect(page).to have_css("#nation-pane .pe-nation__table", visible: :all)
    expect(page).to have_no_css("#nation-pane .pe-nation__table[data-stale]", visible: :all)

    expect(ship_numbers).to eq(%w[4 9 7])
  end
end
