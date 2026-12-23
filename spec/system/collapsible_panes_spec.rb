require "rails_helper"

# R-171
RSpec.describe "Collapsing the play page's panes", type: :system do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha", status: "running") }
  let(:country) do
    FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia", broke_sanctuary_at: Time.current)
  end
  let(:cells) do
    (-20..20).flat_map do |y|
      (-8..8).select { |x| (x + y).even? }.map { |x| { "x" => x, "y" => y, "char" => "-", "tier" => "sighted", "sect" => nil } }
    end
  end

  before do
    text = (1..80).map { |i| "Line #{i}, about 0,0.\n" }.join + "Announcements are read in the Messages pane.\n"
    Scrollback.create!(country: country, recent: text)
    allow(EmpireGateway).to receive_messages(
      open_session: { "id" => "sess-1", "phase" => "playing" }, close_session: nil, sector_map: cells,
      nation: { "country" => {}, "ships" => [], "planes" => [], "land" => [], "nukes" => [] }
    )
    sign_in_as(user)
    visit_play_page
  end

  def visit_play_page
    visit game_play_path(game)
    expect(page).to have_css("turbo-frame#map-pane[complete]", visible: :all)
  end

  # The size and place of an element on the page.
  def box(selector)
    find(selector, visible: :all).evaluate_script("(({ x, y, width, height }) => ({ x, y, width, height }))(this.getBoundingClientRect())")
  end

  def transcript_at_end?
    evaluate_script("(t => t.scrollHeight - t.scrollTop - t.clientHeight < 5)(document.getElementById('empire-transcript'))")
  end

  it "leaves a bar for each: the sidebar at the left, the map at the top, the sector box at the right" do
    before = box("#empire-transcript")

    click_button "Collapse the sidebar"
    expect(page).to have_no_css("h1", text: "alpha")
    expect(box(".pe-shell__sidebar")).to include("x" => 0, "width" => 32)
    expect(box("#empire-transcript")["x"]).to be < before["x"]

    click_button "Collapse the sector box"
    sector_box = box("#sector-inspector")
    expect(sector_box["width"]).to eq(32)
    expect(sector_box["x"]).to be > box(".pe-map-layout__map")["x"] + box(".pe-map-layout__map")["width"]

    click_button "Collapse the map"
    expect(page).to have_no_css("td[data-x='0'][data-y='0']")
    expect(page).to have_no_button("Zoom in")
    expect(box(".pe-map-layout__map")["height"]).to eq(32)
    expect(box("#empire-transcript")["height"]).to be > before["height"] * 1.5
    expect(transcript_at_end?).to be(true)
  end

  it "opens each again where it was, with the transcript still at its end" do
    execute_script("document.querySelector('.pe-map-layout__map .pe-modal__scroll').scrollTop = 120")
    execute_script("document.querySelector('.pe-shell__sidebar').scrollTop = 90")
    before = [ box(".pe-shell__sidebar"), box(".pe-map-layout__map"), box("#sector-inspector"), box("#empire-transcript") ]

    # The sidebar's [-] scrolled away with it; the bar's [+] is in view.
    find_button("Collapse the sidebar").execute_script("this.click()")
    [ "map", "sector box" ].each { |name| click_button "Collapse the #{name}" }
    [ "sidebar", "map", "sector box" ].each { |name| click_button "Open the #{name}" }

    expect([ box(".pe-shell__sidebar"), box(".pe-map-layout__map"), box("#sector-inspector"), box("#empire-transcript") ])
      .to eq(before)
    expect(evaluate_script("document.querySelector('.pe-map-layout__map .pe-modal__scroll').scrollTop")).to eq(120)
    expect(evaluate_script("document.querySelector('.pe-shell__sidebar').scrollTop")).to eq(90)
    expect(transcript_at_end?).to be(true)
  end

  it "keeps the choice for later visits, past the browser closing" do
    click_button "Collapse the sidebar"
    click_button "Collapse the map"
    visit_play_page

    expect(page).to have_button("Open the sidebar").and have_button("Open the map")
      .and have_button("Collapse the sector box")
    # A cookie with no expiry would go when the browser closes.
    expect(page.driver.browser.manage.cookie_named("collapsed_panes")[:expires]).to be > 300.days.from_now

    click_button "Open the sidebar"
    click_button "Open the map"
    visit_play_page
    expect(page).to have_button("Collapse the sidebar").and have_button("Collapse the map")
  end

  it "still opens Messages from the transcript, and shows a clicked sector in the sector box" do
    click_button "Collapse the sidebar"
    click_button "Collapse the map"

    first(".pe-transcript__coord", text: "0,0").click
    expect(find("#sector-inspector")).to have_text(/sector 0,0/i)
    expect(box(".pe-map-layout__map")["height"]).to eq(32)
    expect(page).to have_button("Open the map")

    click_button "Messages pane"
    within("dialog[aria-label='Message log']") do
      expect(page).to have_button("Close")
      click_button "Close"
    end
    expect(page).to have_no_css("dialog[aria-label='Message log']")
  end
end
