require "rails_helper"

# The pretend game of Empire behind the homepage. Its rules
# (app/javascript/background_game.js) take a seed and count steps, so whole
# games are played here at once; the page itself is watched only for what the
# drawing adds.
RSpec.describe "The game behind the homepage", type: :system do
  # Reads the canvas, so two readings differ only if something was drawn.
  def map_pixels
    page.evaluate_script("document.querySelector('.pe-background-game__map').toDataURL()")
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
  def play(seeds:, columns:, rows:)
    page.evaluate_async_script(<<~JS, seeds.to_a, columns, rows)
      const [seeds, columns, rows, done] = arguments
      import("background_game").then(({ BackgroundGame, STEPS_PER_SECOND }) => {
        done(seeds.map((seed) => {
          const game = new BackgroundGame({ seed, columns, rows })
          const sanctuaries = game.sectors.filter((sector) => sector.glyph === "s").length
          const homes = game.countries.map((country) => country.home.length)
          const flashes = []
          while (!game.over) {
            game.step().flashes.forEach(({ at, kind }) => flashes.push([game.now / STEPS_PER_SECOND, at, kind]))
          }
          const first = {}
          game.events.forEach((event) => { first[event.kind] ??= event.step / STEPS_PER_SECOND })
          return {
            countries: game.countries.length, sanctuaries, homes, first, flashes,
            absent: game.countries.filter((country) => country.absent).length,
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

    it "leaves the sanctuary of a country that never plays alone to the end" do
      absent = play(seeds: 1..30, columns: 61, rows: 44).select { |game| game["absent"].positive? }

      expect(absent).not_to be_empty
      expect(absent.map { |game| game["map"].count("s") }).to all(eq(2))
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

    it "says what is happening, then fades out and starts another game on a new map" do
      visit_homepage
      # Moves the page's own loop on by `seconds`, a frame at a time.
      play_on = lambda do |seconds|
        with_controller("for (let i = 0; i < #{seconds * 20}; i++) game_controller.advance(50)")
      end
      map = "return game_controller.game.sectors.map((sector) => sector.island !== null ? 1 : 0).join('')"
      with_controller("game_controller.pause()")
      first_map = with_controller(map)

      play_on.call(20)
      expect(page).to have_css(".pe-background-game__news", text: /\S/)

      with_controller("while (!game_controller.game.over) game_controller.advance(50)")
      expect(page).to have_css(".pe-background-game__news", text: "The game is over.")
      play_on.call(5)
      expect(page).to have_no_css(".pe-background-game__map.is-shown")

      play_on.call(2)
      expect(page).to have_css(".pe-background-game__map.is-shown")
      expect(with_controller(map)).not_to eq(first_map)
      expect(with_controller("return game_controller.game.over")).to be(false)
    end
  end
end
