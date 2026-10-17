require "rails_helper"

# The map page walks a typed route in JavaScript (app/javascript/empire_directions.js)
# while the server walks the same string in Ruby (Empire::Directions). This spec
# loads the JavaScript module in the browser and compares it with the Ruby walk.
RSpec.describe "Route walking in Ruby and JavaScript", type: :system do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia") }

  # [origin x, origin y, route]. Neither walk wraps at the world edge: both
  # return unbounded coordinates, so negative and large values are included.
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

  before do
    allow(EmpireGateway).to receive(:open_session)
      .and_return({ "id" => "sess-1", "phase" => "playing" })
    allow(EmpireGateway).to receive(:send_line)
  end

  def javascript_walk(x, y, route)
    page.evaluate_async_script(<<~JS, x, y, route)
      const done = arguments[arguments.length - 1]
      import("empire_directions")
        .then((module) => done(module.walkRoute(arguments[0], arguments[1], arguments[2]).map((p) => [p.x, p.y])))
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
  end

  it "has cases that exercise h, v and m so the comparison cannot pass vacuously" do
    expect(cases).not_to be_empty
    %w[h v m].each do |letter|
      expect(cases.any? { |_x, _y, route| route.downcase.include?(letter) }).to be(true), "no case uses #{letter}"
    end
  end
end
