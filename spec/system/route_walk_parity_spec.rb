require "rails_helper"

# The map page walks a typed route in JavaScript (app/javascript/empire_directions.js)
# while the server walks the same string in Ruby (Empire::Directions). This spec
# loads the JavaScript module in the browser and compares it with the Ruby walk.
RSpec.describe "Route walking in Ruby and JavaScript", type: :system do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia") }

  # [origin x, origin y, route], walked without a world size, so the
  # coordinates are unbounded: negative and large values are included.
  let(:cases) do
    [
    [ 0, 0, "" ],
    [ 0, 0, "jjj" ],
    [ 6, 0, "ggg" ],
    [ 0, 0, "yugjbn" ],
    [ 0, 0, "jjhjj" ],
    [ 0, 0, "hjj" ],
    [ 0, 0, "jvj" ],
    [ 0, 0, "mjmuv" ],
    [ 4, 2, "JUNH" ],
    [ 0, 0, "jxq1 j" ],
    [ -4, 0, "ggyy" ],
    [ 250, 120, "jjjnn" ]
    ]
  end

  # [origin x, origin y, route, world width, world height], walked with the
  # world's size, so each step wraps around its edge as Empire's does.
  let(:wrapped_cases) do
    [
    [ 30, -14, "jj", 64, 32 ],
    [ -32, 0, "gyb", 64, 32 ],
    [ 0, 15, "nnbb", 64, 32 ],
    [ 1, -16, "yuu", 64, 32 ],
    [ 6, 0, "jjjjjjjjjj", 16, 8 ],
    [ 7, 3, "nnnnnnnnn", 16, 8 ],
    [ 0, 0, "jjhjj", 16, 8 ]
    ]
  end

  before do
    allow(EmpireGateway).to receive(:open_session)
      .and_return({ "id" => "sess-1", "phase" => "playing" })
    allow(EmpireGateway).to receive(:send_line)
  end

  def javascript_walk(x, y, route, width = nil, height = nil)
    page.evaluate_async_script(<<~JS, x, y, route, width, height)
      const done = arguments[arguments.length - 1]
      const world = arguments[3] ? { width: arguments[3], height: arguments[4] } : null
      import("empire_directions")
        .then((module) => done(module.walkRoute(arguments[0], arguments[1], arguments[2], world).map((p) => [p.x, p.y])))
        .catch((error) => done({ error: String(error) }))
    JS
  end

  # R-64
  it "lands on the same sectors for every route" do
    sign_in_as(user)
    visit game_play_path(game)
    expect(page).to have_field("command_line")

    cases.each do |x, y, route|
      expect(javascript_walk(x, y, route))
        .to eq(Empire::Directions.walk(x, y, route)), "walk of #{route.inspect} from #{x},#{y} differs"
    end

    wrapped_cases.each do |x, y, route, width, height|
      expect(javascript_walk(x, y, route, width, height))
        .to eq(Empire::Directions.walk(x, y, route, world_x: width, world_y: height)),
            "walk of #{route.inspect} from #{x},#{y} in a #{width}x#{height} world differs"
    end
  end

  it "wraps each step around the world's edge the way Empire prints coordinates" do
    expect(Empire::Directions.walk(30, -14, "jj", world_x: 64, world_y: 32)).to eq([ [ 30, -14 ], [ -32, -14 ], [ -30, -14 ] ])
    expect(Empire::Directions.walk(0, 15, "n", world_x: 64, world_y: 32)).to eq([ [ 0, 15 ], [ 1, -16 ] ])
  end

  it "has wrapped cases that cross each edge in each direction, so the comparison cannot pass vacuously" do
    crossings = wrapped_cases.flat_map do |x, y, route, width, height|
      Empire::Directions.walk(x, y, route, world_x: width, world_y: height).each_cons(2).filter_map do |(ax, ay), (bx, by)|
        if (bx - ax).abs > 2 then (bx < ax ? :right : :left)
        elsif (by - ay).abs > 1 then (by < ay ? :down : :up)
        end
      end
    end
    expect(crossings.uniq).to contain_exactly(:right, :left, :down, :up)
  end

  it "has cases that exercise h, v and m so the comparison cannot pass vacuously" do
    expect(cases).not_to be_empty
    %w[h v m].each do |letter|
      expect(cases.any? { |_x, _y, route| route.downcase.include?(letter) }).to be(true), "no case uses #{letter}"
    end
  end
end
