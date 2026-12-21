require "rails_helper"

# Through the browser: the shared form, its time-zone field and the end form,
# on the player's pages (D-85).
RSpec.describe "A player creating and ending a game", type: :system do
  include ActiveJob::TestHelper

  let(:player) { FactoryBot.create(:user) }
  let(:zone) { "Pacific/Auckland" }

  before do
    sign_in_as(player)
    page.driver.browser.execute_cdp("Emulation.setTimezoneOverride", timezoneId: zone)
  end

  it "creates a game from the games list, starting at a time in the browser's zone, then ends it" do
    visit games_path
    click_link "Create a game"

    expect(page).to have_css(".pe-zone-name", text: zone, exact_text: true, count: 2)
    fill_in "Name", with: "weekend"
    fill_in "Number of countries", with: "4"
    page.execute_script("document.getElementById('game_starts_at').value = '#{3.days.from_now.in_time_zone(zone).strftime("%Y-%m-%dT%H:00")}'")
    click_button "Create game"

    expect(page).to have_text("Your game is being set up")
    game = Game.find_by!(name: "weekend")
    expect(game.created_by).to eq(player)
    expect(game.starts_at).to eq(Time.find_zone(zone).parse(3.days.from_now.in_time_zone(zone).strftime("%Y-%m-%dT%H:00")))

    fill_in "Reason (shown on the game page)", with: "Changed my mind"
    accept_confirm { click_button "End this game" }

    expect(page).to have_text("weekend is finished")
    expect(game.reload).to be_finished
    expect(game.ending_reason).to eq("Changed my mind")
  end
end
