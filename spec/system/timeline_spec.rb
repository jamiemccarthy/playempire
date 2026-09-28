require "rails_helper"

# The replay timeline: a finished game's scrub bar, world chart, and per-turn
# command list. This drives a real browser so the Turbo frame navigation and
# the range-slider submit actually run, not just render.
RSpec.describe "Replay timeline", type: :system do
  let(:game) do
    FactoryBot.create(:game, name: "alpha", status: "finished", finished_at: Time.current)
  end
  let!(:country) { FactoryBot.create(:country, game: game, name: "Freedonia") }

  before do
    # Turn 1 has one inhabited sector (0,0); turn 2 has two ((0,0) and (2,2)).
    snap = WorldSnapshot.capture!(
      game: game, turn: 1,
      tables: { "sect" => [ { "xloc" => 0, "yloc" => 0, "owner" => 1 } ],
                "nat" => [ { "cnum" => 1, "cname" => "Freedonia" } ],
                "ship" => [], "plane" => [], "land" => [], "nuke" => [] }
    )
    snap.update_column(:captured_at, Time.utc(2026, 9, 23, 10, 0, 0))
    WorldSnapshot.capture!(
      game: game, turn: 2,
      tables: { "sect" => [ { "xloc" => 0, "yloc" => 0, "owner" => 2 },
                            { "xloc" => 2, "yloc" => 2, "owner" => 2 } ],
                "nat" => [ { "cnum" => 2, "cname" => "Sylvania" } ],
                "ship" => [], "plane" => [], "land" => [], "nuke" => [] }
    )

    Command.create!(game: game, country: country, sequence: 1,
                    issued_at: Time.utc(2026, 9, 23, 10, 5, 0), turn: 1, command: "census",
                    output: Command.gzip(JSON.generate([ { kind: "data", runs: [ { text: "ok", highlight: false } ] } ])))
    Command.create!(game: game, country: country, sequence: 2,
                    issued_at: Time.utc(2026, 9, 23, 10, 35, 0), turn: 2, command: "move 5 5",
                    output: Command.gzip(JSON.generate([ { kind: "data", runs: [ { text: "ok", highlight: false } ] } ])))
  end

  # Drive the range slider the same way a released drag would: set the value
  # and dispatch change, which is what the timeline controller listens for.
  def scrub_to(turn)
    page.execute_script(
      "const s = document.querySelector('input[name=turn]');" \
      "s.value = #{turn};" \
      "s.dispatchEvent(new Event('change', { bubbles: true }))"
    )
  end

  context "as an anonymous visitor (the game is finished)" do
    it "renders the latest turn and its commands" do
      visit game_timeline_path(game)

      expect(page).to have_text("Turn 2 of 2")
      expect(page).to have_text("move 5 5")
      expect(page).to have_no_text("census")
      # Turn 2's map has its two inhabited sectors drawn.
      expect(page).to have_css(".pe-map__cell--own", count: 2)
    end

    it "scrubs to an earlier turn and back with the frame links" do
      visit game_timeline_path(game)

      click_link "earlier"
      expect(page).to have_text("Turn 1 of 2")
      expect(page).to have_text("census")
      expect(page).to have_no_text("move 5 5")
      expect(page).to have_css(".pe-map__cell--own", count: 1)

      click_link "later"
      expect(page).to have_text("Turn 2 of 2")
      expect(page).to have_text("move 5 5")
      expect(page).to have_css(".pe-map__cell--own", count: 2)
    end

    it "scrubs with the range slider, one request per settled position" do
      visit game_timeline_path(game)

      scrub_to(1)
      expect(page).to have_text("Turn 1 of 2")
      expect(page).to have_text("census")
      expect(page).to have_css(".pe-map__cell--own", count: 1)
    end
  end
end
