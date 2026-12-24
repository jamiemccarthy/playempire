require "rails_helper"

# The replay of a finished game, in a real browser: the map plays and scrubs
# from one request, and the commands follow it when it comes to rest.
RSpec.describe "Replay timeline", type: :system do
  let(:game) do
    FactoryBot.create(:game, name: "alpha", status: "finished", finished_at: Time.current)
  end
  let!(:country) { FactoryBot.create(:country, game: game, name: "Freedonia") }

  def capture(turn, owners, ships: [])
    WorldSnapshot.capture!(game: game, turn: turn, tables: {
      "sect" => owners.map { |x, owner| { "xloc" => x, "yloc" => 0, "des" => 4, "owner" => owner, "effic" => 50 } },
      "nat" => [ { "cnum" => 1, "cname" => "Freedonia", "xcap" => 0, "ycap" => 0 },
                 { "cnum" => 2, "cname" => "Sylvania", "xcap" => 4, "ycap" => 0 } ],
      "ship" => ships, "plane" => [], "land" => [], "nuke" => []
    })
  end

  def command(sequence, turn, line)
    Command.create!(game: game, country: country, sequence: sequence, turn: turn, command: line,
                    issued_at: Time.utc(2026, 9, 23, 10, sequence, 0),
                    output: Command.gzip(JSON.generate([ { kind: "data", runs: [ { text: "ok", highlight: false } ] } ])))
  end

  before do
    capture(1, { 0 => 1, 2 => 0, 4 => 2 })
    capture(2, { 0 => 1, 2 => 1, 4 => 2 })
    capture(3, { 0 => 1, 2 => 1, 4 => 1 }, ships: [ { "uid" => 1, "owner" => 1, "xloc" => 2, "yloc" => 0 } ])
    command(1, 1, "census")
    command(2, 3, "attack 4,0")
  end

  def scrub_to(turn)
    page.execute_script(<<~JS, turn)
      const slider = document.querySelector("input[name=turn]")
      slider.value = arguments[0]
      slider.dispatchEvent(new Event("input", { bubbles: true }))
      slider.dispatchEvent(new Event("change", { bubbles: true }))
    JS
  end

  def owned_by(number) = ".pe-world__sector[data-owner='#{number}']"

  # R-177
  it "opens on the last turn, with its commands" do
    visit game_timeline_path(game)

    expect(page).to have_text("Turn 3 of 3")
    expect(page).to have_css(owned_by(1), count: 3)
    expect(page).to have_text("attack 4,0")
    expect(page).to have_no_text("census")
  end

  # R-177
  it "scrubs back and forward, loading the commands of the turn it rests on" do
    visit game_timeline_path(game)

    scrub_to(1)
    expect(page).to have_text("Turn 1 of 3")
    expect(page).to have_css(owned_by(1), count: 1)
    expect(page).to have_css(owned_by(2), count: 1)
    expect(page).to have_css(".pe-world__name", text: "Sylvania")
    expect(page).to have_no_css(".pe-world__unit")
    expect(page).to have_text("census")
    expect(page).to have_no_text("attack 4,0")

    scrub_to(3)
    expect(page).to have_css(owned_by(1), count: 3)
    expect(page).to have_no_css(".pe-world__name", text: "Sylvania")
    expect(page).to have_css(".pe-world__unit", count: 1)
    expect(page).to have_text("attack 4,0")
  end

  # R-177
  it "plays the game from the start to its end, telling what happened" do
    visit game_path(game)
    click_button "Play"

    expect(page).to have_text("Freedonia claims 1 sector")
    expect(page).to have_css("#{owned_by(1)}[data-flash='claimed']")
    expect(page).to have_text("Freedonia takes the capital of Sylvania")
    expect(page).to have_css("#{owned_by(1)}[data-flash='battle']")
    expect(page).to have_text("Turn 3 of 3")
    expect(page).to have_button("Play")
    expect(page.evaluate_script("performance.getEntriesByType('resource').filter(({ name }) => name.endsWith('/movie')).length")).to eq(1)
  end

  # R-176
  it "says what a sector is when the pointer is over it" do
    visit game_path(game)
    find("#{owned_by(1)}[data-x='2']").hover

    expect(page).to have_css(".pe-map__tooltip", text: "(2, 0) wilderness owned by Freedonia 50% efficient", normalize_ws: true)
  end

  # R-177
  it "says so when the replay doesn't load, and tries again the next time" do
    visit game_path(game)
    page.execute_script("window.realFetch = window.fetch; window.fetch = () => Promise.reject(new Error('offline'))")
    click_button "Play"
    expect(page).to have_text("The replay didn't load. Try again.")

    page.execute_script("window.fetch = window.realFetch")
    click_button "Play"
    expect(page).to have_text("Freedonia claims 1 sector")
  end
end
