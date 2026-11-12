require "rails_helper"

# Empire's world wraps: in a world 16 sectors wide, j from 6,0 lands on -8,0.
# The map here spans the whole width of row 0, from -8,0 on the left to 6,0 on
# the right, so a route across the edge has a cell on both sides.
RSpec.describe "Routes across the world's edge", type: :system do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha", world_x: 16, world_y: 8) }
  let!(:country) do
    FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia",
                                 broke_sanctuary_at: Time.current)
  end

  let(:row_xs) { (-8..6).step(2).to_a }

  before do
    allow(EmpireGateway).to receive(:open_session).and_return({ "id" => "sess-1", "phase" => "playing" })
    allow(EmpireGateway).to receive(:send_line)
    allow(EmpireGateway).to receive(:close_session)
    allow(EmpireGateway).to receive(:sector_map).and_return(cells)
    allow(EmpireGateway).to receive(:nation)
      .and_return({ "country" => {}, "ships" => [], "planes" => [], "land" => [], "nukes" => [] })

    sign_in_as(user)
    visit game_play_path(game)
    expect(page).to have_css("td[data-x='-8'][data-y='0']")
    expect(page).to have_css("td[data-x='6'][data-y='0']")
  end

  # Each route polyline's points, and the arrowhead's tip, in viewport pixels.
  def route_geometry
    page.evaluate_script(<<~JS)
      (() => {
        const svg = document.querySelector("svg.pe-map__path")
        const s = svg.getBoundingClientRect()
        const toPage = p => [s.left + p.x, s.top + p.y]
        return {
          lines: [...svg.querySelectorAll("polyline")].map(line => [...line.points].map(toPage)),
          tip: toPage(svg.querySelector("polygon").points[0])
        }
      })()
    JS
  end

  def cell_center(x, y)
    page.evaluate_script(<<~JS)
      (() => {
        const c = document.querySelector('td[data-x="#{x}"][data-y="#{y}"]').getBoundingClientRect()
        return [c.left + c.width / 2, c.top + c.height / 2]
      })()
    JS
  end

  def cell_width
    page.evaluate_script("document.querySelector('td[data-x=\"0\"][data-y=\"0\"]').getBoundingClientRect().width")
  end

  def distance(a, b) = Math.hypot(a[0] - b[0], a[1] - b[1])

  context "with a typed route" do
    let(:cells) { row_xs.map { |x| { "x" => x, "y" => 0, "char" => "-", "tier" => "owned", "sect" => nil } } }

    # R-65
    it "draws a step across the edge as a line leaving one side and one coming in at the other, with the arrowhead on the destination" do
      fill_in "command_line", with: "move c 4,0 1 jjj"
      expect(page).to have_css("svg.pe-map__path polyline", count: 2, visible: :all)

      geometry = route_geometry
      leaving, arriving = geometry["lines"]
      expect(distance(leaving.first, cell_center(4, 0))).to be < 1
      expect(distance(arriving.last, cell_center(-6, 0))).to be < 14
      expect(distance(geometry["tip"], cell_center(-6, 0))).to be < 1

      # No piece of the line runs across the map: the longest step is from one
      # sector to the next, two columns apart.
      longest = geometry["lines"].flat_map { |line| line.each_cons(2).map { |a, b| distance(a, b) } }.max
      expect(longest).to be <= 2 * cell_width + 1
    end
  end

  context "with a click on a destination for navigate" do
    let(:cells) do
      row_xs.map do |x|
        if x == 4
          { "x" => 4, "y" => 0, "char" => "h", "tier" => "owned", "nav" => "harbor", "sect" => { "effic" => 100, "mobil" => 0 } }
        else
          { "x" => x, "y" => 0, "char" => ".", "tier" => "sighted", "sect" => nil }
        end
      end
    end

    # R-130
    it "takes the short way round, across the edge" do
      fill_in "command_line", with: "navigate 4,0 "
      expect(page).to have_css("[data-controller~='map-interaction'][data-map-click='fill']")
      find("td[data-x='-6'][data-y='0']").click

      expect(page).to have_field("command_line", with: "navigate 4,0 jjjh")
    end
  end
end
