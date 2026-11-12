require "rails_helper"

RSpec.describe "Route preview on the play page", type: :system do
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

  describe "route preview" do
    let(:cells) do
      [
        { "x" => 0, "y" => 0, "char" => "c", "tier" => "owned", "sect" => nil },
        { "x" => 2, "y" => 0, "char" => "c", "tier" => "owned", "sect" => nil },
        { "x" => 4, "y" => 0, "char" => "c", "tier" => "owned", "sect" => nil }
      ]
    end

    def bestpath_reply(text)
      { "lines" => [ { "runs" => [ { "text" => text } ] } ], "prompt" => nil, "discarded" => nil }
    end

    def wait_for_route_command(name)
      expect(page).to have_css(".pe-cmdhelp__command", text: name)
      Timeout.timeout(Capybara.default_max_wait_time) do
        sleep 0.05 until page.evaluate_script(<<~JS) == name
          window.Stimulus.getControllerForElementAndIdentifier(
            document.querySelector('[data-controller~="map-interaction"]'), "map-interaction"
          ).routeCommand
        JS
      end
    end

    # R-75
    it "fills Empire's route into the command line and draws it" do
      stub_map(cells)
      allow(EmpireGateway).to receive(:run_command)
        .and_return(bestpath_reply("Best path from 0,0 to 4,0 is jjh (cost 0.200)"))
      sign_in_and_visit
      expect(page).to have_css("td[data-x='4'][data-y='0']")

      type_command("move c 0,0 10 ")
      wait_for_route_command("move")
      page.find("td[data-x='4'][data-y='0']").click

      expect(page).to have_field("command_line", with: "move c 0,0 10 jjh")
      expect(page).to have_css("svg.pe-map__path polyline", visible: :all)
      expect(EmpireGateway).to have_received(:run_command).with(hash_including(line: "bestpath 0,0 4,0"))
      expect(EmpireGateway).not_to have_received(:send_line)
    end

    # R-75
    it "fills the clicked coordinate for move when Empire offers no route" do
      stub_map(cells)
      allow(EmpireGateway).to receive(:run_command)
        .and_return(bestpath_reply("No owned path from 0,0 to 4,0 exists!"))
      sign_in_and_visit
      expect(page).to have_css("td[data-x='4'][data-y='0']")

      type_command("move c 0,0 10 ")
      wait_for_route_command("move")
      page.find("td[data-x='4'][data-y='0']").click

      expect(page).to have_field("command_line", with: "move c 0,0 10 4,0")
    end

    # R-75
    it "fills an explore's route into a sector not owned, through the owned sector next to it" do
      stub_map(cells + [ { "x" => 6, "y" => 0, "char" => "-", "tier" => "sighted", "sect" => nil } ])
      allow(EmpireGateway).to receive(:run_command)
        .and_return(bestpath_reply("Best path from 0,0 to 4,0 is jjh (cost 0.400)"))
      sign_in_and_visit
      expect(page).to have_css("td[data-x='6'][data-y='0']")

      type_command("explore m 0,0 1 ")
      wait_for_route_command("explore")
      page.find("td[data-x='6'][data-y='0']").click

      expect(page).to have_field("command_line", with: "explore m 0,0 1 jjjh")
      expect(EmpireGateway).to have_received(:run_command).with(hash_including(line: "bestpath 0,0 @6,0:1"))
    end

    # R-75
    it "leaves an explore as typed and says why when no owned sector next to the destination can be reached" do
      stub_map(cells + [ { "x" => 10, "y" => 0, "char" => "-", "tier" => "sighted", "sect" => nil } ])
      allow(EmpireGateway).to receive(:run_command).and_return(bestpath_reply(""))
      sign_in_and_visit
      expect(page).to have_css("td[data-x='10'][data-y='0']")

      type_command("explore m 0,0 1 ")
      wait_for_route_command("explore")
      page.find("td[data-x='10'][data-y='0']").click

      expect(page).to have_css("#command-status", text: "Can't explore to 10,0")
      expect(page).to have_field("command_line", with: "explore m 0,0 1 ")
    end

    # R-75
    it "fills a one-step explore's route without asking Empire, even into a sector not owned" do
      stub_map(cells + [ { "x" => 1, "y" => 1, "char" => "-", "tier" => "sighted", "sect" => nil } ])
      allow(EmpireGateway).to receive(:run_command)
      sign_in_and_visit
      expect(page).to have_css("td[data-x='1'][data-y='1']")

      type_command("explore m 0,0 1 ")
      wait_for_route_command("explore")
      page.find("td[data-x='1'][data-y='1']").click

      expect(page).to have_field("command_line", with: "explore m 0,0 1 nh")
      expect(EmpireGateway).not_to have_received(:run_command)
    end

    # R-75
    it "asks nothing of Empire before the amount is typed" do
      stub_map(cells)
      allow(EmpireGateway).to receive(:run_command)
      sign_in_and_visit
      expect(page).to have_css("td[data-x='4'][data-y='0']")

      type_command("move c 0,0 ")
      wait_for_route_command("move")
      page.find("td[data-x='4'][data-y='0']").click
      page.find("td[data-x='2'][data-y='0']").click

      expect(page).to have_field("command_line", with: "move c 0,0 ")
      expect(EmpireGateway).not_to have_received(:run_command)
    end
  end
end
