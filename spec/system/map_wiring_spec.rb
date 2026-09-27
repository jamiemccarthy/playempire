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

  # Dispatches a command:input event on the .pe-shell element, the same
  # way command_controller's inputChanged() does.
  def type_command(text)
    page.execute_script(
      "document.querySelector('[data-controller~=\"command\"]').dispatchEvent(" \
      "new CustomEvent('command:input', { detail: { text: #{text.to_json} }, bubbles: true }))"
    )
  end

  # Stubs the map pane so it renders cells with data-x / data-y attributes.
  def stub_map(cells)
    allow(EmpireGateway).to receive(:sector_map).and_return(cells)
  end

  describe "coordinate highlighting (Y1)" do
    it "highlights the cell matching a typed x,y coordinate" do
      pending "the play page's map/pane regions do not render in this environment; needs the dev Empire/gateway or a map stub"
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
      pending "the play page's map/pane regions do not render in this environment; needs the dev Empire/gateway or a map stub"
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

  describe "direction route drawing (Y2/Y3)" do
    it "draws an SVG path when direction letters follow a coordinate" do
      pending "the play page's map/pane regions do not render in this environment; needs the dev Empire/gateway or a map stub"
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
      pending "the play page's map/pane regions do not render in this environment; needs the dev Empire/gateway or a map stub"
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
  end

  describe "click-to-fill (Y4/Y5)" do
    it "inserts a coordinate into the command input when the current argument is a sector" do
      pending "the play page's map/pane regions do not render in this environment; needs the dev Empire/gateway or a map stub"
      stub_map([
        { "x" => 0, "y" => 0, "char" => "c", "tier" => "owned", "sect" => nil },
        { "x" => 2, "y" => 0, "char" => ".", "tier" => "sighted", "sect" => nil },
        { "x" => 4, "y" => 0, "char" => "-", "tier" => "sighted", "sect" => nil }
      ])

      sign_in_and_visit
      expect(page).to have_css("td[data-x='0'][data-y='0']")

      # Type a command so the help endpoint resolves to "move" and the
      # current argument is <SECT> (the second argument).
      type_command("move c")

      # Wait for the help fetch to settle.
      expect(page).to have_css(".pe-cmdhelp__command", text: "move")

      # Click a map cell.
      page.find("td[data-x='2'][data-y='0']").click

      expect(page).to have_field("command_line", with: /2,0/)
    end

    it "does not insert a coordinate when the server is asking a question" do
      pending "the play page's map/pane regions do not render in this environment; needs the dev Empire/gateway or a map stub"
      stub_map([
        { "x" => 0, "y" => 0, "char" => "c", "tier" => "owned", "sect" => nil }
      ])

      sign_in_and_visit
      expect(page).to have_css("td[data-x='0'][data-y='0']")

      # Set the input value and dispatch the input event.
      page.execute_script(
        "const input = document.querySelector('#command_line');" \
        "input.value = 'move c';" \
        "input.dispatchEvent(new Event('input', { bubbles: true }));"
      )

      # Simulate the server entering an asking state.
      page.execute_script(
        "document.querySelector('[data-controller~=\"command\"]').dispatchEvent(" \
        "new CustomEvent('command:asking', { detail: { asking: true }, bubbles: true }))"
      )

      page.find("td[data-x='0'][data-y='0']").click

      expect(page).to have_field("command_line", with: "move c")
    end
  end

  describe "data attributes on map cells" do
    it "renders data-x and data-y on every cell" do
      pending "the play page's map/pane regions do not render in this environment; needs the dev Empire/gateway or a map stub"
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
