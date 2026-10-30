require "rails_helper"

RSpec.describe "The while-you-were-away summary", type: :system do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha", turn: 43) }
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia") }
  let!(:rival) { FactoryBot.create(:country, game: game, number: 2, name: "Sylvania") }
  let(:away_since) { 3.hours.ago }

  before do
    country.update_columns(last_seen_turn: 40, last_seen_at: away_since)
    allow(EmpireGateway).to receive(:open_session)
      .and_return({ "id" => "sess-1", "phase" => "playing", "awaiting" => "command" })
    allow(EmpireGateway).to receive(:send_line)
    allow(EmpireGateway).to receive(:nation).and_return({ "country" => {}, "ships" => [], "planes" => [], "land" => [], "nukes" => [] })
    allow(EmpireGateway).to receive(:sector_map).and_return([])
    allow(EmpireGateway).to receive(:news).and_return([
      { "actor" => 2, "action" => 1, "victim" => 1, "times" => 1, "duration" => 0,
        "time" => 1.hour.ago.to_i, "story" => [ "infantry capture %s territory", "y" ] }
    ])
  end

  # R-102
  it "shows the summary once headlines naming the country arrive, with the turns missed" do
    sign_in_as(user)
    visit game_play_path(game)

    expect(page).to have_css(".pe-away", text: "Sylvania infantry capture Freedonia territory")
    expect(page).to have_css(".pe-away", text: /While you were away \(turns 41–43\)/i)
  end

  # R-101
  it "shows when a headline happened, in the browser's own time zone, on hover" do
    sign_in_as(user)
    visit game_play_path(game)
    item = find(".pe-away__headlines li", text: "Sylvania infantry capture Freedonia territory")

    expected = page.evaluate_script(<<~JS, item["data-local-time-datetime-value"])
      new Date(arguments[0]).toLocaleString(undefined, {
        year: "numeric", month: "short", day: "numeric", hour: "numeric", minute: "2-digit", timeZoneName: "short"
      })
    JS
    expect(item[:title]).to eq(expected)
    expect(item[:title]).not_to match(/\A\d{4}-\d{2}-\d{2}/)
  end

  # R-102
  it "stays hidden when no messages arrived and no headlines name the country" do
    allow(EmpireGateway).to receive(:news).and_return([])
    sign_in_as(user)
    visit game_play_path(game)

    expect(page).to have_css("turbo-frame#away-headlines[complete]", visible: :all)
    expect(page).to have_no_css(".pe-away")
  end

  # R-102
  it "goes away when dismissed, and stays away on the next load" do
    sign_in_as(user)
    visit game_play_path(game)
    expect(page).to have_css(".pe-away")

    within(".pe-away") { click_button "Dismiss" }
    expect(page).to have_no_css(".pe-away")

    visit game_play_path(game)
    expect(page).to have_field("command_line")
    expect(page).to have_no_css(".pe-away")
  end

  # R-102
  it "keeps the last seen turn current while the page stays open" do
    sign_in_as(user)
    visit game_play_path(game)
    expect(page).to have_css(".pe-away")
    expect(country.reload.last_seen_turn).to eq(43)

    # An update runs while the page is open; the next heartbeat follows it.
    game.update!(turn: 44)
    page.execute_script("document.querySelector('[data-controller~=seen]').dataset.seenIntervalValue = 200")

    deadline = Time.current + 5
    sleep 0.1 until country.reload.last_seen_turn == 44 || Time.current > deadline
    expect(country.last_seen_turn).to eq(44)
  end
end
