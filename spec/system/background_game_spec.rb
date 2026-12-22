require "rails_helper"

# The pretend game of Empire behind the homepage. Its rules
# (app/javascript/background_game.js) take a seed and count steps, so whole
# games are played here at once; the page itself is watched only for what the
# drawing adds.
RSpec.describe "The game behind the homepage", type: :system do
  # Reads the canvas, so two readings differ only if something was drawn.
  def map_pixels
    page.evaluate_script("document.querySelector('.pe-background-game__map canvas').toDataURL()")
  end

  def drawn_within?(seconds, before)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
    until map_pixels != before
      return false if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      sleep 0.2
    end
    true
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

  # Plays one game for each seed and returns what the examples ask about.
  def play(seeds:, columns:, rows:, quick: false)
    page.evaluate_async_script(<<~JS, seeds.to_a, columns, rows, quick)
      const [seeds, columns, rows, quick, done] = arguments
      import("background_game").then(({ BackgroundGame, STEPS_PER_SECOND }) => {
        done(seeds.map((seed) => {
          const game = new BackgroundGame({ seed, columns, rows, quick })
          const sanctuaries = game.sectors.filter((sector) => sector.glyph === "s").length
          const homes = game.countries.map((country) => country.home.length)
          const flashes = []
          const notices = []
          while (!game.over) {
            game.step().flashes.forEach(({ at, kind }) => flashes.push([game.now / STEPS_PER_SECOND, at, kind]))
            if (game.notice !== (notices.at(-1)?.notice ?? null)) notices.push({ step: game.now, notice: game.notice })
          }
          const first = {}
          game.events.forEach((event) => { first[event.kind] ??= event.step / STEPS_PER_SECOND })
          return {
            events: game.events.filter((e) => !["explore", "designate"].includes(e.kind)),
            countries: game.countries.length, sanctuaries, homes, first, flashes,
            notices, absent: game.countries.filter((country) => country.absent).length,
            designated: [...new Set(game.events.filter((e) => e.kind === "designate").map((e) => e.glyph))],
            map: game.sectors.map((sector) => sector.glyph).join(""),
            log: JSON.stringify(game.events)
          }
        }))
      }).catch((error) => done({ error: String(error) }))
    JS
  end

  # R-156
  describe "its rules" do
    before { visit_homepage }

    it "takes every game through the same stages in order, on a desktop and a phone" do
      [ [ 61, 44 ], [ 18, 42 ] ].each do |columns, rows|
        games = play(seeds: 1..12, columns: columns, rows: rows)

        games.each do |game|
          expect(game["countries"]).to be_between(3, 4)
          expect(game["sanctuaries"]).to eq(game["countries"] * 2)
          expect(game["designated"]).to include("m", "g", "h", "+")

          first = game["first"]
          expect(first["break"]).to be < first["explore"]
          expect(first["explore"]).to be < first["designate"]
          expect(first["designate"]).to be < first["launch"]
          expect(first["launch"]).to be_between(25, 35)
          expect(first["launch"]).to be < first["landing"]
          expect(first["over"]).to be <= 120
        end
        landings = games.map { |game| game["first"]["landing"] }
        expect(landings.count { |at| at <= 60 }).to be >= 9
        expect(landings.max).to be <= 90
      end
    end

    it "lights a hex red at every battle, and never the same hex twice within a second" do
      play(seeds: 1..6, columns: 61, rows: 44).each do |game|
        battles = game["flashes"].select { |_at, _hex, kind| kind == "battle" }
        expect(battles).not_to be_empty
        battles.group_by { |_at, hex, _kind| hex }.each_value do |flashes|
          gaps = flashes.map(&:first).each_cons(2).map { |a, b| b - a }
          expect(gaps).to all(be >= 1)
        end
      end
    end

    it "plays the same game for the same seed and a different one for another" do
      one, again, other = play(seeds: [ 5, 5, 6 ], columns: 61, rows: 44)

      expect(again).to eq(one)
      expect(other["map"]).not_to eq(one["map"])
      expect(other["log"]).not_to eq(one["log"])
    end

    it "finds room for every country on the smallest map, upright or sideways" do
      [ [ 18, 24 ], [ 24, 24 ], [ 40, 24 ] ].each do |columns, rows|
        homes = play(seeds: 1..40, columns: columns, rows: rows).flat_map { |game| game["homes"] }
        expect(homes.min).to be >= 10
      end
    end

    it "sends ships out sooner in a quick game, and invasions with them" do
      play(seeds: 1..12, columns: 61, rows: 44, quick: true).each do |game|
        expect(game["first"]["launch"]).to be_between(13, 18)
        expect(game["first"]["landing"]).to be_between(game["first"]["launch"], 60)
      end
    end

    it "leaves the sanctuary of a country that never plays alone to the end" do
      absent = play(seeds: 1..30, columns: 61, rows: 44).select { |game| game["absent"].positive? }

      expect(absent).not_to be_empty
      expect(absent.map { |game| game["map"].count("s") }).to all(eq(2))
    end
  end

  # R-158
  describe "its treaties" do
    let(:games) { play(seeds: 1..20, columns: 61, rows: 44) }

    before { visit_homepage }

    def between?(event, members)
      members.sort == [ event["country"], event["against"] ].sort
    end

    it "has two countries sign one in every game, and neither attacks the other while it lasts" do
      fights = [ "battle", "landing", "sea battle", "shelling", "bombing", "shot down" ]

      games.each do |game|
        treaties = game["events"].select { |event| event["kind"] == "treaty" }
        expect(treaties).not_to be_empty
        treaties.each do |treaty|
          members = [ treaty["country"], treaty["with"] ]
          expect(members).not_to include(treaty["against"])
          ended = game["events"].find { |e| e["kind"] == "betrayal" && between?(e, members) && e["step"] > treaty["step"] }
          # Fights in the very step a treaty is signed or broken fall either side of it.
          during = (treaty["step"] + 1)...(ended ? ended["step"] : Float::INFINITY)
          expect(game["events"].select { |e| fights.include?(e["kind"]) && during.cover?(e["step"]) && between?(e, members) })
            .to be_empty
        end
      end
    end

    it "posts a notice of each one signed or broken, which stands until the next or until a country in it is beaten" do
      games.each do |game|
        changes = game["events"].select { |event| %w[treaty betrayal eliminated].include?(event["kind"]) }
        game["notices"].each do |posted|
          kind = posted.dig("notice", "kind") || "eliminated"
          expect(changes.any? { |e| e["kind"] == kind && (posted["step"] - e["step"]).between?(0, 1) }).to be(true)
        end
        signed_or_broken = changes.reject { |event| event["kind"] == "eliminated" }
        expect(game["notices"].count { |posted| posted["notice"] }).to eq(signed_or_broken.map { |e| e["step"] }.uniq.size)
      end
    end

    it "has one of the two break it in most games, and usually attack within fifteen seconds" do
      betrayals = games.flat_map do |game|
        game["events"].select { |event| event["kind"] == "betrayal" }.map { |event| [ game, event ] }
      end
      expect(betrayals.size).to be_between(12, 24)

      followed = betrayals.count do |game, betrayal|
        game["events"].any? do |e|
          %w[battle landing].include?(e["kind"]) && e.values_at("country", "against") == betrayal.values_at("country", "against") &&
            e["step"].between?(betrayal["step"], betrayal["step"] + 60)
        end
      end
      expect(followed).to be >= betrayals.size * 0.7
    end
  end

  # R-160
  describe "its planes" do
    before { visit_homepage }

    # Plays games a step at a time, noting where every plane is.
    let(:flights) do
      page.evaluate_async_script(<<~JS)
        const done = arguments[0]
        import("background_game").then(({ BackgroundGame }) => {
          const seen = { bombings: 0, takeOffs: 0, farApart: 0, crowded: 0, overSea: 0, notAirfield: 0, softened: 0 }
          for (let seed = 1; seed <= 10; seed++) {
            const game = new BackgroundGame({ seed, columns: 61, rows: 44 })
            while (!game.over) {
              const before = new Map(game.planes.map((plane) => [plane, plane.at]))
              const efficiency = game.sectors.map((sector) => sector.efficiency)
              const events = game.events.length
              game.step()
              game.planes.forEach((plane) => {
                const from = before.get(plane)
                if (from !== undefined && from !== plane.at && !game.neighbors[from].includes(plane.at)) seen.farApart += 1
                if (game.isSea(plane.at)) seen.overSea += 1
              })
              if (new Set(game.planes.map((plane) => plane.country)).size < game.planes.length) seen.crowded += 1
              game.events.slice(events).forEach(({ kind, at }) => {
                if (kind === "take off") seen.takeOffs += 1
                if (kind === "take off" && game.sectors[at].glyph !== "*") seen.notAirfield += 1
                if (kind === "bombing") seen.bombings += 1
                if (kind === "bombing" && (efficiency[at] === 0 || game.sectors[at].efficiency < efficiency[at])) seen.softened += 1
              })
            }
          }
          done(seen)
        }).catch((error) => done({ error: String(error) }))
      JS
    end

    it "sends one at a time from a country's airfield, a hex a step, over the sea to bomb a rival's sector" do
      expect(flights["bombings"]).to be > 50
      expect(flights["takeOffs"]).to be >= flights["bombings"]
      expect(flights["overSea"]).to be > 500
      expect(flights.values_at("farApart", "crowded", "notAirfield")).to all(eq(0))
      expect(flights["softened"]).to be >= flights["bombings"] * 0.95
    end

    it "draws one pointing the way it is going" do
      off = with_controller(<<~JS)
        game_controller.pause()
        const at = game_controller.columns * 11 + 6
        return game_controller.game.neighbors[at].map((next, way) => {
          const from = game_controller.centerOf(at), to = game_controller.centerOf(next)
          const turned = []
          const rotate = game_controller.pen.rotate
          game_controller.pen.rotate = (angle) => turned.push(angle)
          game_controller.drawPlane({ at, heading: way, country: 0 }, from.x, from.y)
          delete game_controller.pen.rotate
          const angle = Math.atan2(to.y - from.y, to.x - from.x)
          return Math.abs(Math.sin((turned[0] - angle) / 2))
        })
      JS
      expect(off.size).to eq(6)
      expect(off).to all(be < 0.01)
    end
  end

  # R-157
  describe "on the page" do
    def prefer_reduced_motion(value)
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia",
                                      features: [ { name: "prefers-reduced-motion", value: value } ])
    end

    after { prefer_reduced_motion("") }

    it "plays by itself, out of the way of the pointer and of screen readers, asking the server for nothing" do
      visit_homepage
      requests = page.evaluate_script("performance.getEntriesByType('resource').length")
      before = map_pixels

      # Nobody breaks sanctuary for the first few seconds.
      expect(drawn_within?(8, before)).to be(true)
      expect(page.evaluate_script("performance.getEntriesByType('resource').length")).to eq(requests)
      expect(page).to have_css(".pe-background-game[aria-hidden=true]")
      expect(page.evaluate_script("getComputedStyle(document.querySelector('.pe-background-game')).pointerEvents")).to eq("none")
      expect(page.evaluate_script("document.elementFromPoint(20, 20).closest('.pe-background-game')")).to be_nil
    end

    it "shows a still map, partway through a game, to someone who prefers reduced motion" do
      prefer_reduced_motion("reduce")
      visit_homepage
      # The page's font arriving draws the same map once more.
      page.evaluate_async_script("document.fonts.ready.then(() => setTimeout(arguments[0], 200))")
      before = map_pixels
      step = with_controller("return game_controller.game.now")

      expect(step).to be > 100
      expect(drawn_within?(1.5, before)).to be(false)
      expect(with_controller("return game_controller.game.now")).to eq(step)
    end

    it "stops while the tab is hidden and carries on from there when it is shown" do
      visit_homepage
      set_hidden = lambda do |hidden|
        page.execute_script(<<~JS, hidden)
          Object.defineProperty(document, "hidden", { value: arguments[0], configurable: true })
          document.dispatchEvent(new Event("visibilitychange"))
        JS
      end

      set_hidden.call(true)
      step = with_controller("return game_controller.game.now")
      sleep 1
      expect(with_controller("return game_controller.game.now")).to eq(step)

      set_hidden.call(false)
      sleep 1
      expect(with_controller("return game_controller.game.now")).to be_between(step + 1, step + 8)
    end

    it "opens on a quick game already ten seconds in, and starts the next from the beginning" do
      visit_homepage
      expect(with_controller("return [game_controller.game.quick, game_controller.game.now >= 40]")).to eq([ true, true ])

      expect(with_controller("game_controller.start(); return [game_controller.game.quick, game_controller.game.now]")).to eq([ false, 0 ])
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
      expect(with_controller("return game_controller.game.over")).to be(false)
    end
  end

  # R-159
  describe "its news" do
    let(:minor) { { text: "A launches a destroyer.", kind: "launch", importance: 0, at: 200 } }
    let(:better) { { text: "A sinks a ship.", kind: "sinking", importance: 1, at: 201 } }
    let(:major) { { text: "A takes the capital of B!", kind: "capital taken", importance: 3, at: 202 } }
    let(:beaten) { { text: "B is no more.", kind: "eliminated", importance: 3, at: 203 } }
    let(:strike) { { text: "A drops a nuclear warhead on B.", kind: "warhead", importance: 4, at: 204 } }

    before { visit_without_playing }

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

    it "shows the most important headline waiting, and every major one in turn" do
      expect(news(better, minor)).to eq(better[:text])
      expect(news(major, minor, beaten)).to eq(better[:text])
      expect(news(after: 1)).to eq(major[:text])
      expect(news(minor, after: 3)).to eq(major[:text])
      expect(news(after: 1)).to eq(beaten[:text])
    end

    it "fades a headline after five seconds if nothing follows it" do
      expect(news(minor)).to eq(minor[:text])
      expect(news(after: 4.9)).to eq(minor[:text])
      expect(news(after: 0.2)).to be_nil
      expect(page).to have_css(".pe-background-game__news", style: { "opacity" => "0" }, visible: :all)
    end

    it "marks the place a headline is about, and only that one" do
      news(better)
      news(minor, after: 3)

      expect(page).to have_css(".pe-background-game__marker--news", count: 1)
      expect(marker("news", 200).first).to be < 0.5
    end

    it "shows a nuclear strike at once, with a much larger marker, on a phone too" do
      news(major)
      expect(news(beaten, strike)).to eq(strike[:text])

      off, width = marker("strike", 204)
      expect(off).to be < 0.5
      expect(width).to be > marker("news", 202).last * 2
      expect(page).to have_css(".pe-background-game__marker--strike", count: 1)

      on_a_phone do
        news(strike)
        expect(page).to have_css(".pe-background-game__marker--strike", count: 1)
      end
    end

    it "keeps a treaty's notice up, apart from the news, until the game changes it" do
      notice("A and B have a treaty against C.")
      expect(page).to have_css(".pe-background-game__marker--treaty", count: 2)
      news(major)
      news(minor, after: 20)
      news(after: 20)
      expect(page).to have_css(".pe-background-game__treaty.is-shown", text: "A and B have a treaty against C.")

      notice("A broke its treaty with B!", kind: "betrayal")
      expect(page).to have_css(".pe-background-game__treaty.is-shown", text: "A broke its treaty with B!")

      notice(nil)
      expect(page).to have_no_css(".pe-background-game__treaty.is-shown")
    end

    it "shows the treaty notice on a phone, above the title, but not the news" do
      on_a_phone do
        news(major)
        notice("Grand Fenwick and San Serriffe have a treaty against Lower Morrow.")
        expect(page).to have_css(".pe-background-game__treaty", text: "Grand Fenwick")
        expect(page).to have_no_css(".pe-background-game__news, .pe-background-game__marker--news")

        bottom, title = page.evaluate_script(<<~JS)
          [".pe-background-game__treaty", ".pe-gate__title"].map((selector, i) =>
            document.querySelector(selector).getBoundingClientRect()[i === 0 ? "bottom" : "top"])
        JS
        expect(bottom).to be < title
      end
    end
  end
end
