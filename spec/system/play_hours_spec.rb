require "rails_helper"

# A game's hours of play in the browser: the new-game form's slider and the
# play page as the game closes and opens (D-91).
RSpec.describe "Hours of play", type: :system do
  let(:user) { FactoryBot.create(:user) }

  # The hidden fields' hours, UTC.
  def hours = %w[opens closes].map { |name| find("#game_#{name}_utc_hour", visible: :all).value.to_i }
  def handles = %w[Opens Closes].map { |label| handle(label).value.to_i }
  def handle(label) = find("input[type=range][aria-label='#{label}']")
  def ticks = all(".pe-hours-slider__ticks span").map(&:text)

  # Chrome puts a narrow no-break space before AM and PM.
  def summary = find("#game_hours_summary").text.tr("\u202f", " ")

  # As a drag does: one input event per value passed through.
  def drag(label, *positions)
    positions.each do |position|
      handle(label).execute_script(
        "this.value = arguments[0]; this.dispatchEvent(new Event('input', { bubbles: true }))", position
      )
    end
  end

  def use_zone(zone) = page.driver.browser.execute_cdp("Emulation.setTimezoneOverride", timezoneId: zone)

  # R-168
  describe "the new-game form's slider" do
    let(:zone) { "America/New_York" }

    before do
      sign_in_as(user)
      use_zone(zone)
      # January, so New York is 5 hours behind UTC.
      install_fake_clock(at: Time.utc(2030, 1, 7, 15, 0, 30))
      visit new_game_path
    end

    it "starts at midnight to midnight, on a bar from noon to noon to noon" do
      expect(ticks).to eq(%w[Noon Midnight Noon Midnight Noon])
      expect(handles).to eq([ 12, 36 ])
      expect(hours).to eq([ 0, 0 ])
      expect(summary).to eq("Open around the clock.")
    end

    it "submits whole hours UTC for the hours shown in the browser's zone" do
      drag("Opens", 14, 20)
      drag("Closes", 35, 34)

      expect(summary).to eq("8:00 AM to 10:00 PM, 14 hours a day.")
      expect(hours).to eq([ 13, 3 ])
    end

    it "pulls the other handle along to stay 24 hours apart, either way" do
      drag("Opens", 5)
      expect(handles).to eq([ 5, 29 ])
      drag("Closes", 40)
      expect(handles).to eq([ 16, 40 ])
      expect(summary).to eq("Open around the clock.")
      expect(hours).to eq([ 0, 0 ])
    end

    it "keeps the handles at least an hour apart" do
      drag("Opens", 48)
      expect(handles).to eq([ 35, 36 ])
      drag("Closes", 0)
      expect(handles).to eq([ 35, 36 ])
      expect(summary).to eq("11:00 PM to 12:00 AM, 1 hour a day. Minutes per update can be at most 60, " \
                            "the minutes the game is open each day.")
    end

    it "submits the same hours whichever day's stretch is chosen" do
      drag("Opens", 21)
      drag("Closes", 24)
      afternoon_side = [ summary, hours ]
      drag("Closes", 48)
      drag("Opens", 45)

      expect([ summary, hours ]).to eq(afternoon_side)
      expect(summary).to start_with("9:00 AM to 12:00 PM, 3 hours a day.")
    end

    it "won't submit an interval longer than the hours, or a start outside them" do
      drag("Opens", 23)
      drag("Closes", 24)
      minutes = find_field("Minutes per update")
      expect(minutes.evaluate_script("this.checkValidity()")).to be(false)
      fill_in "Minutes per update", with: "60"
      expect(minutes.evaluate_script("this.checkValidity()")).to be(true)

      # The form loaded with 11:10 AM, inside 11 AM to noon.
      start = find("#game_starts_at")
      expect(start.evaluate_script("this.checkValidity()")).to be(true)
      drag("Closes", 26)
      drag("Opens", 25)
      expect(start.evaluate_script("this.checkValidity()")).to be(false)
      expect(find("#game_starts_at_from_now")).to have_text("Choose a time during the hours of play.")
    end

    context "in a zone half an hour off UTC" do
      let(:zone) { "Asia/Kolkata" }

      it "moves the whole bar to the half hour, so every position is the top of an hour UTC" do
        expect(ticks.map { |tick| tick.tr("\u202f", " ") })
          .to eq([ "12:30 PM", "12:30 AM", "12:30 PM", "12:30 AM", "12:30 PM" ])
        drag("Opens", 20)
        drag("Closes", 30)
        expect(summary).to eq("8:30 AM to 6:30 PM, 10 hours a day.")
        expect(hours).to eq([ 3, 13 ])
      end
    end
  end

  # R-168
  it "creates a game with the chosen hours, and shows them again when the form comes back with an error" do
    FactoryBot.create(:game, name: "taken")
    sign_in_as(user)
    use_zone("America/New_York")
    visit new_game_path
    fill_in "Name", with: "taken-name"
    drag("Opens", 0, 30)
    drag("Closes", 48)
    # Past the browser's own checks, so the server's refusal is what comes back.
    page.execute_script("document.querySelector('form[action=\"#{games_path}\"]').noValidate = true")
    page.execute_script("document.getElementById('game_starts_at').value = ''")
    drawn = [ hours, summary ]
    click_button "Create game"

    expect(page).to have_text("The start time must be at least")
    expect([ hours, summary ]).to eq(drawn)
  end

  # R-169
  it "changes an open play page over at closing and opening time" do
    closing = Time.utc(2030, 1, 8, 3)
    game = FactoryBot.create(:game, name: "alpha", status: "running",
                             settings: { "opens_utc_hour" => 13, "closes_utc_hour" => 3 })
    FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia")
    allow(EmpireGateway).to receive(:open_session).and_return({ "id" => "sess-1", "phase" => "playing" })
    sign_in_as(user)
    use_zone("America/New_York")
    install_fake_clock(at: closing - 10.seconds)
    visit game_play_path(game)

    expect(page).to have_button("Send", disabled: false)
    expect(page).to have_no_css(".pe-play-closed")
    expect(find("#game-clock").text.tr("\u202f", " ")).to include("8:00 AM to 10:00 PM EST")

    advance_fake_clock(11)
    expect(page).to have_button("Send", disabled: true)
    expect(find(".pe-play-closed").text.tr("\u202f", " ")).to start_with("The game is closed until 8:00 AM EST.")

    # The field still takes a line, but Enter doesn't send it.
    allow(EmpireGateway).to receive(:send_line)
    fill_in "command_line", with: "census"
    find_field("command_line").send_keys(:enter)
    expect(page).to have_field("command_line", with: "census")

    advance_fake_clock(10.hours.to_i)
    expect(page).to have_button("Send", disabled: false)
    expect(page).to have_no_css(".pe-play-closed")
    expect(EmpireGateway).not_to have_received(:send_line)
  end
end
