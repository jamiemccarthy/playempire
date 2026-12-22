require "rails_helper"

# The pretend game of Empire behind the homepage. These are smoke tests: its
# rules (app/javascript/background_game.js) take a seed and count steps, so each
# rule is checked in one short game on the smallest map, with a seed whose game
# has every kind of event in it.
RSpec.describe "The game behind the homepage", type: :system do
  # Reads the canvas, so two readings differ only if something was drawn.
  def map_pixels
    page.evaluate_script("document.querySelector('.pe-background-game__map canvas').toDataURL()")
  end

  # Runs JavaScript with the page's controller as `game_controller`.
  def with_controller(script)
    page.evaluate_script(<<~JS)
      (() => {
        const game_controller = window.Stimulus.getControllerForElementAndIdentifier(
          document.querySelector(".pe-background-game"), "background-game")
        #{script}
      })()
    JS
  end

  def visit_homepage
    visit "/"
    expect(page).to have_css(".pe-background-game__map.is-shown")
  end

  # Plays one whole game and returns what the examples ask about.
  def play(seed: 14)
    page.evaluate_async_script(<<~JS, seed)
      const [seed, done] = arguments
      import("background_game").then(({ BackgroundGame, FEWEST_COLUMNS, FEWEST_ROWS, STEPS_PER_SECOND }) => {
        const game = new BackgroundGame({ seed, columns: FEWEST_COLUMNS, rows: FEWEST_ROWS })
        const homes = game.countries.map((country) => country.home.length)
        const battles = []
        const notices = []
        let jumps = 0
        while (!game.over) {
          const planes = new Map(game.planes.map((plane) => [plane, plane.at]))
          game.step().flashes.forEach(({ at, kind }) => { if (kind === "battle") battles.push([game.now / STEPS_PER_SECOND, at]) })
          if (game.notice !== (notices.at(-1) ?? null)) notices.push(game.notice)
          game.planes.forEach((plane) => {
            const from = planes.get(plane) ?? plane.at
            if (from !== plane.at && !game.neighbors[from].includes(plane.at)) jumps += 1
          })
        }
        const first = {}
        game.events.forEach((event) => { first[event.kind] ??= event.step / STEPS_PER_SECOND })
        done({ homes, battles, first, jumps, notices: notices.filter(Boolean).map((notice) => notice.kind),
               events: game.events, map: game.sectors.map((sector) => sector.glyph).join("") })
      }).catch((error) => done({ error: String(error) }))
    JS
  end

  # R-156
  it "plays a whole game through its stages, the same one each time for a seed" do
    visit_homepage
    game = play

    expect(game["homes"].size).to be_between(3, 4)
    expect(game["homes"].min).to be >= 10
    stages = game["first"].values_at("break", "explore", "designate", "launch", "landing", "over")
    expect(stages).to eq(stages.sort)
    expect(stages.last).to be <= 120
    expect(game["battles"]).not_to be_empty
    game["battles"].group_by(&:last).each_value do |flashes|
      expect(flashes.map(&:first).each_cons(2).map { |a, b| b - a }).to all(be >= 1)
    end

    expect(play).to eq(game)
    expect(play(seed: 15)["map"]).not_to eq(game["map"])
  end

  # R-158
  it "has two countries sign a treaty, keep it until one breaks it, and posts a notice of each" do
    visit_homepage
    game = play
    changes, fights = %w[treaty betrayal], [ "battle", "landing", "sea battle", "shelling", "bombing", "shot down" ]
    signed_or_broken = game["events"].select { |event| changes.include?(event["kind"]) }

    expect(signed_or_broken.map { |event| event["kind"] }.uniq).to match_array(changes)
    expect(game["notices"]).to eq(signed_or_broken.map { |event| event["kind"] })

    signed_or_broken.select { |event| event["kind"] == "treaty" }.each do |treaty|
      members = treaty.values_at("country", "with").sort
      between = game["events"].select { |event| event["step"] > treaty["step"] && event.values_at("country", "against").compact.sort == members }
      ended = between.find { |event| event["kind"] == "betrayal" }
      # Fights in the very step a treaty is broken fall either side of it.
      kept = between.select { |event| ended.nil? || event["step"] < ended["step"] }
      expect(kept.map { |event| event["kind"] } & fights).to be_empty
    end
  end

  # R-160
  it "sends planes from airfields to bomb rivals, a hex a step, each drawn pointing the way it is going" do
    visit_homepage
    game = play
    expect(game["first"]["take off"]).to be < game["first"]["bombing"]
    expect(game["jumps"]).to eq(0)

    off = with_controller(<<~JS)
      game_controller.pause()
      const at = game_controller.columns * 11 + 6
      return game_controller.game.neighbors[at].map((next, way) => {
        const from = game_controller.centerOf(at), to = game_controller.centerOf(next)
        const turned = []
        game_controller.pen.rotate = (angle) => turned.push(angle)
        game_controller.drawPlane({ at, heading: way, country: 0 }, from.x, from.y)
        delete game_controller.pen.rotate
        return Math.abs(Math.sin((turned[0] - Math.atan2(to.y - from.y, to.x - from.x)) / 2))
      })
    JS
    expect(off.size).to eq(6)
    expect(off).to all(be < 0.01)
  end

  # R-157
  describe "on the page" do
    def prefer_reduced_motion(value)
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia",
                                      features: [ { name: "prefers-reduced-motion", value: value } ])
    end

    after { prefer_reduced_motion("") }

    def step
      with_controller("return game_controller.game.now")
    end

    def playing?
      with_controller("return game_controller.frame !== null")
    end

    it "opens on a quick game ten seconds in, which plays by itself, out of the way, and stops while the tab is hidden" do
      visit_homepage
      requests = page.evaluate_script("performance.getEntriesByType('resource').length")
      expect(with_controller("return game_controller.game.quick")).to be(true)
      opened = step
      expect(opened).to be >= 40
      Timeout.timeout(5) { sleep 0.05 until step > opened }

      expect(page.evaluate_script("performance.getEntriesByType('resource').length")).to eq(requests)
      expect(page).to have_css(".pe-background-game[aria-hidden=true]")
      expect(page.evaluate_script("document.elementFromPoint(20, 20).closest('.pe-background-game')")).to be_nil

      [ true, false ].each do |hidden|
        page.execute_script(<<~JS, hidden)
          Object.defineProperty(document, "hidden", { value: arguments[0], configurable: true })
          document.dispatchEvent(new Event("visibilitychange"))
        JS
        expect(playing?).to be(!hidden)
      end
    end

    it "shows a still map, partway through a game, to someone who prefers reduced motion" do
      prefer_reduced_motion("reduce")
      visit_homepage

      expect(step).to be > 100
      expect(playing?).to be(false)
    end

    it "brightens the winner's land, fades a finished game out and starts another game on a new map" do
      visit_homepage
      # Moves the page's own loop on by `seconds`, a frame at a time.
      play_on = lambda do |seconds|
        with_controller("for (let i = 0; i < #{seconds * 20}; i++) game_controller.advance(50)")
      end
      map = "return game_controller.game.sectors.map((sector) => sector.island !== null ? 1 : 0).join('')"
      with_controller("game_controller.pause()")
      first_map = with_controller(map)

      with_controller("while (!game_controller.game.over) game_controller.advance(50)")
      expect(page).to have_css(".pe-background-game__news", text: "The game is over.")
      finished = map_pixels
      play_on.call(2)
      expect(map_pixels == finished).to be(false)
      play_on.call(3)
      expect(page).to have_no_css(".pe-background-game__map.is-shown")

      play_on.call(2)
      expect(page).to have_css(".pe-background-game__map.is-shown")
      expect(with_controller(map)).not_to eq(first_map)
      expect(with_controller("return [game_controller.game.over, game_controller.game.quick]")).to eq([ false, false ])
    end
  end

  # R-159
  describe "its news" do
    let(:minor) { { text: "A launches a destroyer.", kind: "launch", importance: 0, at: 200 } }
    let(:better) { { text: "A sinks a ship.", kind: "sinking", importance: 1, at: 201 } }
    let(:major) { { text: "A takes the capital of B!", kind: "capital taken", importance: 3, at: 202 } }
    let(:beaten) { { text: "B is no more.", kind: "eliminated", importance: 3, at: 203 } }
    let(:strike) { { text: "A drops a nuclear warhead on B.", kind: "warhead", importance: 4, at: 204 } }

    # Stops the game, so the only headlines are the ones an example gives it.
    def visit_without_playing
      visit_homepage
      with_controller("game_controller.pause(); game_controller.headlines = []; game_controller.hideNews()")
    end

    # Adds headlines, lets `after` seconds pass, and returns the one showing.
    def news(*headlines, after: 0)
      with_controller(<<~JS)
        game_controller.headlines.push(...#{headlines.to_json})
        game_controller.showNews(#{after * 1000})
        const line = game_controller.newsTarget
        return line.classList.contains("is-shown") ? line.textContent : null
      JS
    end

    # Puts up a treaty notice, or takes it down, as the game does.
    def notice(text, kind: "treaty", places: [ 300, 310 ])
      value = text && { text: text, kind: kind, members: [ 0, 1 ], places: places }
      with_controller("game_controller.game.notice = #{value.to_json}; game_controller.showTreaty()")
    end

    # How far a marker is from the middle of a sector, and how wide it is.
    def marker(kind, at)
      with_controller(<<~JS).values_at("off", "width")
        const { left, top, width, height } = game_controller.markers("#{kind}")[0].style
        const { x, y } = game_controller.centerOf(#{at})
        const size = parseFloat(width)
        return { width: size, off: Math.hypot(parseFloat(left) + size / 2 - x, parseFloat(top) + parseFloat(height) / 2 - y) }
      JS
    end

    def on_a_phone
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
      visit_without_playing
      yield
    ensure
      page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    end

    it "shows the most important headline first and marks its place, a nuclear strike at once, and fades the last" do
      visit_without_playing
      expect(news(better, minor)).to eq(better[:text])
      expect(news(major, minor, beaten)).to eq(better[:text])
      expect(news(after: 1)).to eq(major[:text])
      expect(news(minor, after: 3)).to eq(major[:text])
      expect(page).to have_css(".pe-background-game__marker--news", count: 1)
      off, width = marker("news", 202)
      expect(off).to be < 0.5

      expect(news(strike)).to eq(strike[:text])
      strike_off, strike_width = marker("strike", 204)
      expect(strike_off).to be < 0.5
      expect(strike_width).to be > width * 2

      expect(news(after: 4)).to eq(beaten[:text])
      expect(news(after: 4.9)).to eq(beaten[:text])
      expect(news(after: 0.2)).to be_nil
    end

    it "keeps a treaty's notice up until the game changes it, on a phone too, where other news is left out" do
      on_a_phone do
        notice("Grand Fenwick and San Serriffe have a treaty against Lower Morrow.")
        expect(page).to have_css(".pe-background-game__marker--treaty", count: 2)
        news(major)
        news(after: 20)
        expect(page).to have_css(".pe-background-game__treaty.is-shown", text: "Grand Fenwick")
        bottom, title = page.evaluate_script(<<~JS)
          [".pe-background-game__treaty", ".pe-gate__title"].map((selector, i) =>
            document.querySelector(selector).getBoundingClientRect()[i === 0 ? "bottom" : "top"])
        JS
        expect(bottom).to be < title

        news(major)
        expect(page).to have_no_css(".pe-background-game__news, .pe-background-game__marker--news")
        news(strike)
        expect(page).to have_css(".pe-background-game__marker--strike", count: 1)

        notice("A broke its treaty with B!", kind: "betrayal")
        expect(page).to have_css(".pe-background-game__treaty.is-shown", text: "A broke its treaty with B!")
        notice(nil)
        expect(page).to have_no_css(".pe-background-game__treaty.is-shown")
      end
    end
  end
end
