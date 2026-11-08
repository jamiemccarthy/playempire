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

  before do
    allow(EmpireGateway).to receive(:open_session).and_return({ "id" => "sess-1", "phase" => "playing" })
    @gateway_calls = Hash.new(0)
    allow(EmpireGateway).to receive(:send_line) { @gateway_calls[:send_line] += 1 }
    allow(EmpireGateway).to receive(:nation) do
      @gateway_calls[:nation] += 1
      { "country" => { "xcap" => 0, "ycap" => 0 }, "ships" => ships, "planes" => [], "land" => [], "nukes" => [] }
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

  def ship_numbers
    page.all("#nation-pane tr[data-unit-kind='ships'] td:first-child", visible: :all).map(&:text)
  end

  # R-127
  it "sorts the ship table by a clicked heading, keeping the sort when the pane refreshes" do
    calls_before = @gateway_calls.dup

    within("#nation-pane") { click_button "Fleet" }
    expect(ship_numbers).to eq(%w[4 9 7])
    within("#nation-pane") { click_button "Fleet" }
    expect(ship_numbers).to eq(%w[7 9 4])
    within("#nation-pane") { click_button "Mobility" }
    expect(ship_numbers).to eq(%w[4 9 7])
    expect(@gateway_calls).to eq(calls_before)

    page.execute_script("document.querySelector('#nation-pane .pe-nation__table').dataset.stale = 'true'")
    page.execute_script("document.querySelector('#nation-pane').reload()")
    expect(page).to have_css("#nation-pane .pe-nation__table", visible: :all)
    expect(page).to have_no_css("#nation-pane .pe-nation__table[data-stale]", visible: :all)

    expect(ship_numbers).to eq(%w[4 9 7])
  end
end
