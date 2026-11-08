require "rails_helper"

RSpec.describe "Navigate routes on the map", type: :system do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:country) do
    FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia",
                                 broke_sanctuary_at: Time.current)
  end

  def sea(x, y) = { "x" => x, "y" => y, "char" => ".", "tier" => "sighted", "sect" => nil }
  def land(x, y) = { "x" => x, "y" => y, "char" => "-", "tier" => "sighted", "sect" => nil }

  # Row 0: the player's harbor at 0,0, sea to 6,0, land at 8,0, sea at 10,0,
  # nothing known at 12,0 and sea again at 14,0. Row 1 is sea, row -1 land,
  # so the only way past 8,0 is through row 1.
  let(:cells) do
    [ { "x" => 0, "y" => 0, "char" => "h", "tier" => "owned", "nav" => "harbor", "sect" => { "effic" => 100, "mobil" => 0 } },
      sea(2, 0), sea(4, 0), sea(6, 0), land(8, 0), sea(10, 0), sea(14, 0) ] +
      [ 1, 3, 5, 7, 9, 11, 13 ].flat_map { |x| [ sea(x, 1), land(x, -1) ] }
  end

  # How Empire prints a ship doesn't matter here, so these are written by
  # hand. Ship 3 is in fleet a but has no crew, so it can't be the flagship.
  def ship(uid, x, fleet: "", milit: 5)
    { "uid" => uid, "name" => "", "type_name" => "fb   fishing boat", "type_flags" => %w[fish canal], "type_frnge" => 0,
      "fleet" => fleet, "xloc" => x, "yloc" => 0, "effic" => 100, "mobil" => 30, "civil" => 0, "milit" => milit }
  end

  let(:ships) { [ ship(5, 0, fleet: "a"), ship(3, 4, fleet: "a", milit: 0), ship(2, 6, fleet: "b"), ship(9, 2), ship(7, 10) ] }

  before do
    allow(EmpireGateway).to receive(:open_session).and_return({ "id" => "sess-1", "phase" => "playing" })
    allow(EmpireGateway).to receive(:send_line)
    allow(EmpireGateway).to receive(:close_session)
    allow(EmpireGateway).to receive(:sector_map).and_return(cells)
    allow(EmpireGateway).to receive(:nation)
      .and_return({ "country" => {}, "ships" => ships, "planes" => [], "land" => [], "nukes" => [] })

    sign_in_as(user)
    visit game_play_path(game)
    expect(page).to have_css("td[data-x='0'][data-y='0']")
    expect(page).to have_css("#nation-pane tr[data-unit-kind='ships']", count: 5, visible: :all)
  end

  # How far, in pixels, the route's first point sits from the center of a cell.
  def route_start_offset(x, y)
    page.evaluate_script(<<~JS)
      (() => {
        const svg = document.querySelector("svg.pe-map__path")
        const start = svg.querySelector("polyline").points[0]
        const s = svg.getBoundingClientRect()
        const c = document.querySelector('td[data-x="#{x}"][data-y="#{y}"]').getBoundingClientRect()
        return Math.hypot(s.left + start.x - (c.left + c.width / 2), s.top + start.y - (c.top + c.height / 2))
      })()
    JS
  end

  def draws_from(x, y)
    expect(page).to have_css("svg.pe-map__path polyline", visible: :all)
    expect(route_start_offset(x, y)).to be < 1
  end

  # R-130
  describe "a typed path" do
    it "starts at a numbered ship's sector" do
      fill_in "command_line", with: "navigate 9 jj"

      draws_from(2, 0)
    end

    it "starts at a fleet's flagship, its lowest-numbered ship with a crew" do
      fill_in "command_line", with: "navigate a j"

      draws_from(0, 0)
    end

    it "starts at the first ship of a list that can sail" do
      fill_in "command_line", with: "navigate 3/2 g"

      draws_from(6, 0)
    end

    it "starts at a sector given as the ships, as before" do
      fill_in "command_line", with: "navigate 4,0 j"

      draws_from(4, 0)
    end

    it "draws nothing for ships it can't work out, such as a condition or a ship not in the Nation pane" do
      fill_in "command_line", with: "navigate * jj"
      expect(page).to have_css(".pe-cmdhelp__arg--current", text: /path/i)
      expect(page).to have_no_css("svg.pe-map__path", visible: :all)

      fill_in "command_line", with: "navigate 44 jj"
      expect(page).to have_no_css("svg.pe-map__path", visible: :all)
    end

    it "marks a step into land the map shows as refused, but never one into a sector it shows nothing in" do
      fill_in "command_line", with: "navigate 2 j"
      expect(page).to have_css("svg.pe-map__path path.pe-map__route-refused", visible: :all)

      fill_in "command_line", with: "navigate 7 jj"
      expect(page).to have_css("svg.pe-map__path polyline", visible: :all)
      expect(page).to have_no_css("svg.pe-map__path path.pe-map__route-refused", visible: :all)
    end
  end

  # R-130
  describe "a click on a destination" do
    def type_ships(text)
      fill_in "command_line", with: text
      expect(page).to have_css("[data-controller~='map-interaction'][data-map-click='fill']")
    end

    it "fills in the fewest-steps route around land the map shows, ending in h" do
      type_ships("navigate 5 ")
      find("td[data-x='10'][data-y='0']").click

      expect(page).to have_field("command_line", with: /\Anavigate 5 [yugjbn]{6}h\z/)
      letters = find_field("command_line").value.split.last
      points = Empire::Directions.walk(0, 0, letters)
      expect(points.last).to eq([ 10, 0 ])
      expect(points).not_to include([ 8, 0 ])
      expect(points.map(&:last)).not_to include(-1)
    end

    it "replaces a path already typed after the ships" do
      type_ships("navigate a jjjj")
      find("td[data-x='4'][data-y='0']").click

      expect(page).to have_field("command_line", with: "navigate a jjh")
    end

    it "puts the coordinate there instead when no route reaches it" do
      type_ships("navigate 5 ")
      find("td[data-x='8'][data-y='0']").click

      expect(page).to have_field("command_line", with: "navigate 5 8,0")
    end

    it "sends nothing to the game" do
      type_ships("navigate 5 ")
      find("td[data-x='10'][data-y='0']").click
      expect(page).to have_field("command_line", with: /h\z/)

      sleep 0.3 # a request the page wrongly sent would be in flight by now
      expect(EmpireGateway).not_to have_received(:send_line)
    end
  end
end
