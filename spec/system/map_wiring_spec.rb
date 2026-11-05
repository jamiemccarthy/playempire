require "rails_helper"

RSpec.describe "Map and command line wiring", type: :system do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:country) do
    FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia",
                                 broke_sanctuary_at: Time.current)
  end

  before do
    allow(EmpireGateway).to receive(:open_session)
      .and_return({ "id" => "sess-1", "phase" => "playing" })
    allow(EmpireGateway).to receive(:send_line)
    allow(EmpireGateway).to receive(:nation).and_return({ "country" => {}, "ships" => [], "planes" => [], "land" => [], "nukes" => [] })
    allow(EmpireGateway).to receive(:close_session)
  end

  def sign_in_and_visit
    sign_in_as(user)
    visit game_play_path(game)
  end

  def type_command(text)
    fill_in "command_line", with: text
  end

  # Stubs the map pane so it renders cells with data-x / data-y attributes.
  def stub_map(cells)
    allow(EmpireGateway).to receive(:sector_map).and_return(cells)
  end

  # R-65
  describe "coordinate highlighting" do
    it "highlights the cell matching a typed x,y coordinate" do
      stub_map([
        { "x" => 0, "y" => 0, "char" => "c", "tier" => "owned", "sect" => nil },
        { "x" => 2, "y" => 0, "char" => ".", "tier" => "sighted", "sect" => nil },
        { "x" => 1, "y" => 1, "char" => "-", "tier" => "sighted", "sect" => nil }
      ])

      sign_in_and_visit

      # Wait for the map pane to load.
      expect(page).to have_css("td[data-x='0'][data-y='0']")

      type_command("move c 2,0 18")

      expect(page).to have_css("td[data-x='2'][data-y='0'].pe-map__cell--highlight")
    end

    it "clears the highlight when the command is cleared" do
      stub_map([
        { "x" => 0, "y" => 0, "char" => "c", "tier" => "owned", "sect" => nil }
      ])

      sign_in_and_visit
      expect(page).to have_css("td[data-x='0'][data-y='0']")

      type_command("move c 0,0 18")
      expect(page).to have_css("td[data-x='0'][data-y='0'].pe-map__cell--highlight")

      type_command("")
      expect(page).to have_no_css(".pe-map__cell--highlight")
    end
  end

  # R-65
  describe "direction route drawing" do
    it "draws an SVG path when direction letters follow a coordinate" do
      stub_map([
        { "x" => 0, "y" => 0, "char" => "c", "tier" => "owned", "sect" => nil },
        { "x" => 2, "y" => 0, "char" => ".", "tier" => "sighted", "sect" => nil },
        { "x" => 4, "y" => 0, "char" => "-", "tier" => "sighted", "sect" => nil }
      ])

      sign_in_and_visit
      expect(page).to have_css("td[data-x='0'][data-y='0']")

      type_command("move c 0,0 18 jjj")

      expect(page).to have_css("svg.pe-map__path polyline", visible: :all)
    end

    it "clears the path when the command is cleared" do
      stub_map([
        { "x" => 0, "y" => 0, "char" => "c", "tier" => "owned", "sect" => nil },
        { "x" => 2, "y" => 0, "char" => ".", "tier" => "sighted", "sect" => nil }
      ])

      sign_in_and_visit
      expect(page).to have_css("td[data-x='0'][data-y='0']")

      type_command("move c 0,0 18 jj")
      expect(page).to have_css("svg.pe-map__path")

      type_command("")
      expect(page).to have_no_css("svg.pe-map__path")
    end

    it "draws no route for direction letters that aren't the path argument" do
      stub_map([
        { "x" => 0, "y" => 0, "char" => "c", "tier" => "owned", "sect" => nil },
        { "x" => -2, "y" => 0, "char" => "-", "tier" => "owned", "sect" => nil },
        { "x" => 2, "y" => 0, "char" => "-", "tier" => "owned", "sect" => nil }
      ])

      sign_in_and_visit
      expect(page).to have_css("td[data-x='0'][data-y='0']")

      # g is west as a direction, and a gold mine as a designation.
      type_command("designate 0,0 g")
      expect(page).to have_css(".pe-cmdhelp__arg--current", text: /type/i)
      expect(page).to have_no_css("svg.pe-map__path", visible: :all)

      # The same letter in move's path argument is a route.
      type_command("move c 0,0 18 g")
      expect(page).to have_css("svg.pe-map__path polyline", visible: :all)
    end

    # How far, in pixels, the route's first point sits from the centre of the
    # origin cell, as [dx, dy] in viewport coordinates.
    def route_start_offset(x, y)
      page.evaluate_script(<<~JS)
        (() => {
          const svg = document.querySelector("svg.pe-map__path")
          const start = svg.querySelector("polyline").points[0]
          const s = svg.getBoundingClientRect()
          const c = document.querySelector('td[data-x="#{x}"][data-y="#{y}"]').getBoundingClientRect()
          return [s.left + start.x - (c.left + c.width / 2), s.top + start.y - (c.top + c.height / 2)]
        })()
      JS
    end

    def scroll_map_to(position)
      page.execute_script(<<~JS)
        const body = document.querySelector(".pe-shell__map-body .pe-modal__scroll")
        body.scrollTop = #{position == :bottom ? "body.scrollHeight" : 0}
      JS
    end

    it "starts the route on the origin cell wherever the map pane is scrolled" do
      # Tall enough that the map pane scrolls. Hex rows: x + y is always even.
      cells = (-30..30).flat_map do |y|
        (-20..20).select { |x| (x + y).even? }.map do |x|
          { "x" => x, "y" => y, "char" => ".", "tier" => "sighted", "sect" => nil }
        end
      end
      stub_map(cells)

      sign_in_and_visit
      expect(page).to have_css("td[data-x='0'][data-y='0']")
      expect(page.evaluate_script(
        "(b => b.scrollHeight > b.clientHeight)(document.querySelector('.pe-shell__map-body .pe-modal__scroll'))"
      )).to be(true)

      # Drawn while scrolled down, then scrolled back: the overlay has to stay
      # on the cell in both, not just where it was drawn.
      scroll_map_to(:bottom)
      type_command("move c 0,0 10 u")
      expect(page).to have_css("svg.pe-map__path polyline", visible: :all)
      route_start_offset(0, 0).each { |d| expect(d.abs).to be < 2 }

      scroll_map_to(:top)
      route_start_offset(0, 0).each { |d| expect(d.abs).to be < 2 }

      type_command("move c 0,0 10 uu")
      route_start_offset(0, 0).each { |d| expect(d.abs).to be < 2 }
    end

    describe "keeping the route's end in sight" do
      before do
        cells = (-30..30).flat_map do |y|
          (-20..20).select { |x| (x + y).even? }.map do |x|
            { "x" => x, "y" => y, "char" => ".", "tier" => "sighted", "sect" => nil }
          end
        end
        stub_map(cells)
      end

      # Scrolls the pane so the cell's bottom edge sits on the pane's bottom edge.
      def put_at_bottom_of_pane(x, y)
        page.execute_script(<<~JS)
          const body = document.querySelector(".pe-shell__map-body .pe-modal__scroll")
          const cell = document.querySelector('td[data-x="#{x}"][data-y="#{y}"]')
          body.scrollTop += cell.getBoundingClientRect().bottom - body.getBoundingClientRect().bottom
        JS
      end

      # How far the cell's bottom sits above the pane's visible bottom edge,
      # in multiples of the cell's height.
      def rows_above_pane_bottom(x, y)
        page.evaluate_script(<<~JS)
          (() => {
            const body = document.querySelector(".pe-shell__map-body .pe-modal__scroll")
            const cell = document.querySelector('td[data-x="#{x}"][data-y="#{y}"]').getBoundingClientRect()
            const visibleBottom = body.getBoundingClientRect().top + body.clientTop + body.clientHeight
            return (visibleBottom - cell.bottom) / cell.height
          })()
        JS
      end

      def map_scroll_top
        page.evaluate_script("document.querySelector('.pe-shell__map-body .pe-modal__scroll').scrollTop")
      end

      it "scrolls the pane as a typed route heads past its bottom edge" do
        sign_in_and_visit
        expect(page).to have_css("td[data-x='0'][data-y='0']")
        put_at_bottom_of_pane(0, 0)

        # n is down and to the right: six steps end at 6,6.
        type_command("move c 0,0 10 nnnnnn")
        expect(page).to have_css("svg.pe-map__path polyline", visible: :all)

        expect(rows_above_pane_bottom(6, 6)).to be_within(0.1).of(2)
      end

      it "still follows a typed route that is first drawn after the map refreshed" do
        sign_in_and_visit
        expect(page).to have_css("td[data-x='0'][data-y='0']")
        put_at_bottom_of_pane(0, 0)
        # Hold the help replies, which say which argument is the path, so the
        # map refreshes before the route can be drawn.
        page.execute_script(<<~JS)
          window.heldHelp = []
          const realFetch = window.fetch
          window.fetch = (url, options) => String(url).includes("#{game_command_help_path(game)}")
            ? new Promise(resolve => window.heldHelp.push(() => resolve(realFetch(url, options))))
            : realFetch(url, options)
        JS

        type_command("move c 0,0 10 nnnnnn")
        page.execute_script(
          "document.getElementById('map-pane').dispatchEvent(new Event('turbo:frame-load'))"
        )
        expect(page).to have_no_css("svg.pe-map__path polyline", visible: :all)
        page.execute_script("window.heldHelp.forEach(release => release())")

        expect(page).to have_css("svg.pe-map__path polyline", visible: :all)
        expect(rows_above_pane_bottom(6, 6)).to be_within(0.1).of(2)
      end

      it "does not scroll when the map refreshes under a route already drawn" do
        sign_in_and_visit
        expect(page).to have_css("td[data-x='0'][data-y='0']")
        type_command("move c 0,0 10 nn")
        expect(page).to have_css("svg.pe-map__path polyline", visible: :all)

        # The player scrolls away from the route to look at something else.
        put_at_bottom_of_pane(0, -20)
        scrolled_to = map_scroll_top

        page.execute_script(
          "document.getElementById('map-pane').dispatchEvent(new Event('turbo:frame-load'))"
        )
        expect(page).to have_css("svg.pe-map__path polyline", visible: :all)
        expect(map_scroll_top).to eq(scrolled_to)
      end
    end
  end

  describe "checking a typed route against the map (5a, 5b)" do
    before do
      stub_map([
        { "x" => 0, "y" => 0, "char" => "c", "tier" => "owned", "sect" => nil },
        { "x" => 1, "y" => -1, "char" => "-", "tier" => "owned", "sect" => nil },
        { "x" => 1, "y" => 1, "char" => "-", "tier" => "sighted", "sect" => nil },
        { "x" => 2, "y" => 0, "char" => ".", "tier" => "sighted", "sect" => nil }
      ])
      sign_in_and_visit
      expect(page).to have_css("td[data-x='0'][data-y='0']")
    end

    it "marks a move into a sector the player does not own, on the map and in the help pane" do
      type_command("move c 0,0 10 n")

      expect(page).to have_css("svg.pe-map__path .pe-map__route--blocked", visible: :all)
      expect(page).to have_css("svg.pe-map__path .pe-map__route-refused", visible: :all)
      expect(page).to have_css(".pe-cmdhelp__arg--invalid", text: /PATH/)
      expect(page).to have_css(".pe-cmdhelp__problem",
                               text: "1,1 isn't yours, and move only enters your own sectors (explore claims new ones)")
    end

    it "lets explore into unowned land, but not across sea" do
      type_command("explore c 0,0 10 n")
      expect(page).to have_css(".pe-cmdhelp__command", text: "explore")
      expect(page).to have_css("svg.pe-map__path .pe-map__route", visible: :all)
      expect(page).to have_no_css(".pe-map__route--blocked", visible: :all)
      expect(page).to have_no_css(".pe-cmdhelp__arg--invalid")

      type_command("explore c 0,0 10 j")
      expect(page).to have_css(".pe-cmdhelp__problem", text: "2,0 is sea, which nothing can move into")
    end

    it "clears the warning when the route is fixed" do
      type_command("move c 0,0 10 n")
      expect(page).to have_css(".pe-cmdhelp__arg--invalid")

      type_command("move c 0,0 10 u")
      expect(page).to have_css(".pe-cmdhelp__arg--current", text: /PATH/)
      expect(page).to have_no_css(".pe-cmdhelp__arg--invalid")
      expect(page).to have_no_css(".pe-map__route--blocked", visible: :all)
    end
  end

  describe "estimating what a typed route costs in mobility" do
    # The capital at 100% packs civilians ten to a unit of weight
    # (item.config), so 100 civilians weigh 10. Entering the wilderness costs
    # 0.4 a unit and the mountain 2.4 (sect.config at 0% efficiency).
    before do
      stub_map([
        { "x" => 0, "y" => 0, "char" => "c", "tier" => "owned",
          "sect" => { "effic" => 100, "road" => 0, "mobil" => 20, "civil" => 1000 } },
        { "x" => 1, "y" => -1, "char" => "-", "tier" => "owned",
          "sect" => { "effic" => 0, "road" => 0, "mobil" => 0, "civil" => 0 } },
        { "x" => 2, "y" => -2, "char" => "^", "tier" => "owned",
          "sect" => { "effic" => 0, "road" => 0, "mobil" => 0, "civil" => 0 } },
        { "x" => 1, "y" => 1, "char" => "-", "tier" => "sighted", "sect" => nil }
      ])
      sign_in_and_visit
      expect(page).to have_css("td[data-x='0'][data-y='0']")
    end

    it "shows the cost against the start sector's mobility" do
      type_command("move c 0,0 100 u")

      expect(page).to have_css(".pe-cmdhelp__mobility",
                               text: "This route uses about 4 of the 20 mobility in 0,0.")
      expect(page).to have_no_css(".pe-map__route--blocked", visible: :all)
    end

    it "refuses the step the start sector hasn't the mobility for" do
      type_command("move c 0,0 100 uu")

      expect(page).to have_css(".pe-cmdhelp__problem",
                               text: "not enough mobility: entering 2,-2 costs about 24, and about 16 is left")
      expect(page).to have_css("svg.pe-map__path .pe-map__route-refused", visible: :all)
      expect(page).to have_no_css(".pe-cmdhelp__mobility")
    end

    it "shows no cost for a route refused for another reason" do
      type_command("move c 0,0 100 n")

      expect(page).to have_css(".pe-cmdhelp__problem", text: /1,1 isn't yours/)
      expect(page).to have_no_css(".pe-cmdhelp__mobility")
    end

    # move moves what the sector holds when asked for more; test prices the
    # amount asked for.
    it "prices a move of more than the sector holds at what it holds" do
      type_command("move c 0,0 5000 u")
      expect(page).to have_css(".pe-cmdhelp__problem",
                               text: "not enough mobility: entering 1,-1 costs about 40, and about 20 is left")

      type_command("test c 0,0 5000 u")
      expect(page).to have_css(".pe-cmdhelp__problem",
                               text: "not enough mobility: entering 1,-1 costs about 200, and about 20 is left")
    end
  end

  # R-65
  describe "click-to-fill" do
    it "inserts a coordinate into the command input when the current argument is a sector" do
      stub_map([
        { "x" => 0, "y" => 0, "char" => "c", "tier" => "owned", "sect" => nil },
        { "x" => 2, "y" => 0, "char" => ".", "tier" => "sighted", "sect" => nil },
        { "x" => 4, "y" => 0, "char" => "-", "tier" => "sighted", "sect" => nil }
      ])

      sign_in_and_visit
      expect(page).to have_css("td[data-x='0'][data-y='0']")

      # Type a command so the help endpoint resolves to "move" and the
      # current argument is <SECT> (the second argument). The trailing space
      # finishes the commodity word; without it, COMM would still be current.
      type_command("move c ")

      # Wait for the help fetch to settle.
      expect(page).to have_css(".pe-cmdhelp__command", text: "move")

      # The click is decided by the map controller's own lookup of the current
      # argument, a separate request from the help pane's, so wait for that one.
      map_arg_type = <<~JS
        window.Stimulus.getControllerForElementAndIdentifier(
          document.querySelector('[data-controller~="map-interaction"]'), "map-interaction"
        ).currentArgType
      JS
      Timeout.timeout(Capybara.default_max_wait_time) do
        sleep 0.05 until page.evaluate_script(map_arg_type) == "SECT"
      end

      # Click a map cell.
      page.find("td[data-x='2'][data-y='0']").click

      expect(page).to have_field("command_line", with: /2,0/)
    end

    it "fills nothing for a click between two sectors, where x + y is odd" do
      stub_map([
        { "x" => 0, "y" => 0, "char" => "c", "tier" => "owned", "sect" => nil },
        { "x" => 2, "y" => 0, "char" => "-", "tier" => "sighted", "sect" => nil }
      ])

      sign_in_and_visit
      expect(page).to have_css("td[data-x='0'][data-y='0']")

      type_command("move c ")
      expect(page).to have_css(".pe-cmdhelp__command", text: "move")
      wait_for_map_arg_type("SECT")

      page.find("td.pe-map__cell--gap").click
      # A sector click afterwards still fills, so the gap's click had its chance.
      page.find("td[data-x='2'][data-y='0']").click

      expect(page).to have_field("command_line", with: "move c 2,0 ")
    end

    def wait_for_map_arg_type(expected)
      map_arg_type = <<~JS
        window.Stimulus.getControllerForElementAndIdentifier(
          document.querySelector('[data-controller~="map-interaction"]'), "map-interaction"
        ).currentArgType
      JS
      Timeout.timeout(Capybara.default_max_wait_time) do
        sleep 0.05 until page.evaluate_script(map_arg_type) == expected
      end
    end

    it "adds a coordinate after the one already typed when the argument offers a sector among alternatives" do
      stub_map([
        { "x" => 0, "y" => 0, "char" => "c", "tier" => "owned", "sect" => nil },
        { "x" => 2, "y" => 0, "char" => "w", "tier" => "owned", "sect" => nil }
      ])

      sign_in_and_visit
      expect(page).to have_css("td[data-x='0'][data-y='0']")

      # distribute <SECTS> <DISTSECT|.|h>: with the first sector typed, the
      # current argument is the choice whose first alternative is a sector.
      type_command("distribute 0,0 ")
      expect(page).to have_css(".pe-cmdhelp__command", text: "distribute")
      wait_for_map_arg_type("DISTSECT|.|h")

      page.find("td[data-x='2'][data-y='0']").click

      expect(page).to have_field("command_line", with: "distribute 0,0 2,0 ")
    end

    it "fills a coordinate when the sector argument's name carries a role word" do
      stub_map([
        { "x" => 0, "y" => 0, "char" => "c", "tier" => "owned", "sect" => nil },
        { "x" => 2, "y" => 0, "char" => "*", "tier" => "owned", "sect" => nil }
      ])

      sign_in_and_visit
      expect(page).to have_css("td[data-x='0'][data-y='0']")

      # mission <TYPE> <PLANES|SHIPS|UNITS> <mission type> <op sect> [<radius>]
      type_command("mission p 1 i ")
      expect(page).to have_css(".pe-cmdhelp__command", text: "mission")
      wait_for_map_arg_type("op sect")

      page.find("td[data-x='2'][data-y='0']").click

      expect(page).to have_field("command_line", with: "mission p 1 i 2,0 ")
    end

    it "shows a crosshair while a click would fill the command, and the pointing hand while it would select" do
      stub_map([
        { "x" => 0, "y" => 0, "char" => "c", "tier" => "owned", "sect" => nil },
        { "x" => 2, "y" => 0, "char" => ".", "tier" => "sighted", "sect" => nil }
      ])
      cursor = "getComputedStyle(document.querySelector('td.pe-map__cell')).cursor"

      sign_in_and_visit
      expect(page).to have_css("td[data-x='0'][data-y='0']")
      expect(page.evaluate_script(cursor)).to eq("pointer")

      type_command("move c ")
      expect(page).to have_css(".pe-cmdhelp__command", text: "move")
      expect(page).to have_css("[data-map-click='fill']")
      expect(page.evaluate_script(cursor)).to eq("crosshair")

      page.execute_script(
        "document.querySelector('[data-controller~=\"command\"]').dispatchEvent(" \
        "new CustomEvent('command:asking', { detail: { asking: true }, bubbles: true }))"
      )
      expect(page).to have_css("[data-map-click='select']")
      expect(page.evaluate_script(cursor)).to eq("pointer")
    end

    it "does not insert a coordinate when the server is asking a question" do
      stub_map([
        { "x" => 0, "y" => 0, "char" => "c", "tier" => "owned", "sect" => nil }
      ])

      sign_in_and_visit
      expect(page).to have_css("td[data-x='0'][data-y='0']")

      fill_in "command_line", with: "move c"

      # Simulate the server entering an asking state.
      page.execute_script(
        "document.querySelector('[data-controller~=\"command\"]').dispatchEvent(" \
        "new CustomEvent('command:asking', { detail: { asking: true }, bubbles: true }))"
      )

      page.find("td[data-x='0'][data-y='0']").click

      expect(page).to have_field("command_line", with: "move c")
    end
  end

  describe "coordinate links in the transcript" do
    # The transcript line is built the way a broadcast batch is.
    def put_transcript_line(text)
      html = ApplicationController.helpers.empire_output({ kind: "batch", lines: [ { runs: [ { text: text } ] } ] })
      page.execute_script("document.querySelector('#empire-transcript').insertAdjacentHTML('beforeend', arguments[0])", html)
    end

    def wait_for_map_arg_type(type)
      js = <<~JS
        window.Stimulus.getControllerForElementAndIdentifier(
          document.querySelector('[data-controller~="map-interaction"]'), "map-interaction"
        ).currentArgType
      JS
      Timeout.timeout(Capybara.default_max_wait_time) do
        sleep 0.05 until page.evaluate_script(js) == type
      end
    end

    # R-93
    it "acts on the command field exactly as clicking the map cell does" do
      stub_map([
        { "x" => 0, "y" => 0, "char" => "c", "tier" => "owned", "sect" => nil },
        { "x" => 2, "y" => 0, "char" => ".", "tier" => "sighted", "sect" => nil }
      ])

      sign_in_and_visit
      expect(page).to have_css("td[data-x='2'][data-y='0']")
      put_transcript_line("Sector 2,0 sighted")

      type_command("move c ")
      expect(page).to have_css(".pe-cmdhelp__command", text: "move")
      wait_for_map_arg_type("SECT")

      page.find("#empire-transcript button.pe-transcript__coord", text: "2,0").click

      expect(page).to have_field("command_line", with: /2,0/)
      expect(page).to have_css("td[data-x='2'][data-y='0'].pe-map__cell--highlight")
    end

    # R-93
    it "does nothing when the map has no cell for the coordinate" do
      stub_map([ { "x" => 0, "y" => 0, "char" => "c", "tier" => "owned", "sect" => nil } ])

      sign_in_and_visit
      expect(page).to have_css("td[data-x='0'][data-y='0']")
      put_transcript_line("Sector 8,2 sighted")

      type_command("move c ")
      expect(page).to have_css(".pe-cmdhelp__command", text: "move")
      wait_for_map_arg_type("SECT")
      page.find("#empire-transcript button.pe-transcript__coord", text: "8,2").click

      expect(page).to have_field("command_line", with: "move c ")
    end
  end

  describe "data attributes on map cells" do
    it "renders data-x and data-y on every cell" do
      stub_map([
        { "x" => 0, "y" => 0, "char" => "c", "tier" => "owned", "sect" => nil },
        { "x" => 2, "y" => 0, "char" => ".", "tier" => "sighted", "sect" => nil }
      ])

      sign_in_and_visit

      expect(page).to have_css("td[data-x='0'][data-y='0']")
      expect(page).to have_css("td[data-x='2'][data-y='0']")
    end
  end
end
