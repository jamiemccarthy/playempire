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

  # R-150
  describe "the start field" do
    before { visit new_game_path }

    def description
      find("#game_starts_at_from_now")
    end

    it "loads an hour ahead, rounded up to 10 minutes, and says how far off that is" do
      value = find_field("Starts at (#{zone})").value
      expect(value[-2..].to_i % 10).to eq(0)
      expect((Time.find_zone(zone).parse(value) - Time.current) / 60).to be_between(59.0, 70.1)
      expect(description).to have_text(/\A(59|6\d|70) minutes from now\z/)
      expect(start_valid?).to be(true)
    end

    it "says how far off a time is in minutes up to two hours, then hours, then days" do
      {
        8 => "7 minutes from now",
        121 => "120 minutes from now",
        122 => "2 hours from now",
        (10 * 60) + 1 => "10 hours from now",
        (39 * 60) + 1 => "39 hours from now",
        (5 * 24 * 60) + 1 => "5 days from now"
      }.each do |minutes, text|
        set_start(minutes_after_this_minute(zone, minutes))
        expect(description).to have_text(/\A#{text}/)
      end
    end

    it "won't submit a time sooner than 10 minutes or later than 30 days, and says why" do
      fill_in "Name", with: "too-soon"

      set_start(minutes_after_this_minute(zone, 9))
      expect(description).to have_text("8 minutes from now. Choose a time at least 10 minutes from now.", exact: true)
      expect(start_valid?).to be(false)

      click_button "Create game"
      expect(page).to have_current_path(new_game_path)
      expect(Game.where(name: "too-soon")).not_to exist

      set_start(minutes_after_this_minute(zone, (31 * 24 * 60) + 1))
      expect(description).to have_text("31 days from now. Choose a time at most 30 days from now.", exact: true)
      expect(start_valid?).to be(false)

      set_start(minutes_after_this_minute(zone, 11))
      expect(description).to have_text("10 minutes from now", exact: true)
      expect(start_valid?).to be(true)
    end
  end
end
