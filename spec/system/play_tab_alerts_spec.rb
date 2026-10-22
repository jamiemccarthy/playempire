require "rails_helper"

RSpec.describe "Alerts while the play tab is hidden", type: :system do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia") }

  before do
    allow(EmpireGateway).to receive(:open_session)
      .and_return({ "id" => "sess-1", "phase" => "playing" })
    allow(EmpireGateway).to receive(:send_line)
  end

  def open_play_page
    sign_in_as(user)
    visit game_play_path(game)
    expect(page).to have_css("turbo-cable-stream-source[connected]", visible: :all)
    @original_title = page.title
  end

  def set_visibility(state)
    page.execute_script(<<~JS)
      Object.defineProperty(document, "visibilityState", { value: "#{state}", configurable: true })
      Object.defineProperty(document, "hidden", { value: #{state == "hidden"}, configurable: true })
      document.dispatchEvent(new Event("visibilitychange"))
    JS
  end

  def deliver(payload)
    EmpireOutputBroadcast.deliver(game: "alpha", country: "Freedonia", payload: payload)
  end

  def fake_notifications(permission)
    page.execute_script(<<~JS)
      window.__notified = []
      window.Notification = class {
        static permission = "#{permission}"
        static requestPermission() { return Promise.resolve(window.Notification.permission) }
        constructor(title, options) { window.__notified.push({ title, body: options.body }) }
        close() {}
      }
    JS
  end

  def notified = page.evaluate_script("window.__notified")

  # R-94
  describe "the tab title" do
    it "counts flashes and informs while hidden" do
      open_play_page
      set_visibility("hidden")

      deliver(kind: "flash", text: "Fleet sighted")
      deliver(kind: "inform", text: "New message from Sylvania")

      expect(page).to have_title("(2) #{@original_title}")
    end

    it "does not count command output or echoes" do
      open_play_page
      set_visibility("hidden")

      deliver(kind: "batch", lines: [ { runs: [ { text: "census done" } ] } ], prompt: { type: "command", minutes: 0, btus: 640 })
      deliver(kind: "echo", text: "census")
      deliver(kind: "flash", text: "marker")

      expect(page).to have_title("(1) #{@original_title}")
    end

    it "counts a new message from the app's own messaging, without a transcript line" do
      open_play_page
      set_visibility("hidden")

      EmpireOutputBroadcast.alert(game: "alpha", country: "Freedonia", kind: "message")

      expect(page).to have_title("(1) #{@original_title}")
      expect(page).to have_no_css(".pe-transcript__line--inform")
    end

    it "clears when the page becomes visible" do
      open_play_page
      set_visibility("hidden")
      deliver(kind: "flash", text: "Fleet sighted")
      expect(page).to have_title("(1) #{@original_title}")

      set_visibility("visible")

      expect(page).to have_title(@original_title, exact: true)
    end

    it "does not count anything while visible" do
      open_play_page

      deliver(kind: "flash", text: "Fleet sighted")

      expect(page).to have_css(".pe-transcript__line--flash")
      expect(page).to have_title(@original_title, exact: true)
    end
  end

  # R-94
  describe "browser notifications" do
    it "are off by default" do
      open_play_page
      fake_notifications("granted")
      set_visibility("hidden")

      deliver(kind: "flash", text: "Fleet sighted")

      expect(page).to have_title("(1) #{@original_title}")
      expect(notified).to eq([])
    end

    it "raise one per counted arrival while hidden once turned on, and not while visible" do
      open_play_page
      fake_notifications("granted")
      check "Browser notifications"
      expect(page).to have_content("On, while this tab is hidden")

      deliver(kind: "flash", text: "seen")
      expect(page).to have_css(".pe-transcript__line--flash")
      expect(notified).to eq([])

      set_visibility("hidden")
      deliver(kind: "flash", text: "one")
      deliver(kind: "inform", text: "two")
      deliver(kind: "batch", lines: [], prompt: { type: "command", minutes: 0, btus: 640 })

      expect(page).to have_title("(2) #{@original_title}")
      expect(notified).to eq([
        { "title" => "alpha", "body" => "Flash from another country" },
        { "title" => "alpha", "body" => "New message" }
      ])
    end

    it "stop when turned off" do
      open_play_page
      fake_notifications("granted")
      check "Browser notifications"
      expect(page).to have_content("On, while this tab is hidden")
      uncheck "Browser notifications"
      set_visibility("hidden")

      deliver(kind: "flash", text: "one")

      expect(page).to have_title("(1) #{@original_title}")
      expect(notified).to eq([])
    end

    it "say so and stay off when the browser has blocked them" do
      open_play_page
      fake_notifications("denied")
      # Reconnect the controller so it reads the permission the fake reports.
      page.execute_script("document.querySelector('[data-tab-alerts-game-value]').setAttribute('data-controller', 'modal')")
      page.execute_script("document.querySelector('[data-tab-alerts-game-value]').setAttribute('data-controller', 'modal tab-alerts')")

      expect(page).to have_content("Notifications are blocked in this browser")
      expect(page).to have_field("Browser notifications", checked: false, disabled: true)
    end
  end
end
