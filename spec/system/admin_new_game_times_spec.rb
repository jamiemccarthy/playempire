require "rails_helper"

RSpec.describe "The admin new-game form's time fields", type: :system do
  let(:admin) { FactoryBot.create(:user, :admin) }
  let(:zone) { "Pacific/Auckland" }

  before do
    sign_in_as(admin)
    page.driver.browser.execute_cdp("Emulation.setTimezoneOverride", timezoneId: zone)
    visit new_admin_game_path
  end

  def minutes_from_now(value)
    local_now = Time.find_zone(zone).now
    (Time.find_zone(zone).parse(value) - local_now) / 60
  end

  # R-108
  it "names the browser's zone in each label" do
    expect(page).to have_css(".pe-zone-name", text: zone, exact_text: true, count: 3)
    expect(page).to have_css("label", text: /starts at \(#{Regexp.escape(zone)}\)/i)
    expect(page).to have_css("label", text: /ends at \(#{Regexp.escape(zone)}\)/i)
    expect(find("#game_time_zone", visible: :hidden).value).to eq(zone)
  end

  # R-108
  it "fills an empty end field with the next 10 minutes on focus and clears an unchanged fill" do
    field = find_field("Ends at (#{zone})")
    expect(field.value).to eq("")

    field.click
    wait = Time.current + Capybara.default_max_wait_time
    sleep 0.05 while find_field("Ends at (#{zone})").value.empty? && Time.current < wait
    value = find_field("Ends at (#{zone})").value
    expect(value).to match(/\A\d{4}-\d\d-\d\dT\d\d:\d\d\z/)
    expect(value[-2..].to_i % 10).to eq(0)
    expect(minutes_from_now(value)).to be_between(-0.1, 10.1)

    fill_in "Name", with: "alpha"
    expect(page).to have_field("Ends at (#{zone})", with: "")
  end

  # R-108
  it "keeps a value the admin already typed" do
    fill_in "Name", with: "alpha"
    page.execute_script("const f = document.getElementById('game_ends_at'); f.value = '2031-01-02T03:04'")
    find_field("Ends at (#{zone})").click
    fill_in "Name", with: "alpha"

    expect(page).to have_field("Ends at (#{zone})", with: "2031-01-02T03:04")
  end

  # R-150
  it "loads the start an hour ahead, rounded up to 10 minutes, and lets the admin choose a past time or none" do
    value = find_field("Starts at (#{zone})").value
    expect(value[-2..].to_i % 10).to eq(0)
    expect(minutes_from_now(value)).to be_between(59.0, 70.1)
    expect(page).to have_css("#game_starts_at_from_now", text: /\A(59|6\d|70) minutes from now\z/)

    set_start(minutes_after_this_minute(zone, -5))
    expect(page).to have_css("#game_starts_at_from_now", text: /\A5 minutes ago\z/)
    expect(start_valid?).to be(true)

    set_start(nil)
    expect(page).to have_css("#game_starts_at_from_now", exact_text: "", visible: :all)
    expect(start_valid?).to be(true)
  end
end
