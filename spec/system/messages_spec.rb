require "rails_helper"

# Two browsers, one message. The point of storing messages in Rails and
# pushing them over the country's stream is that a telegram lands in a
# recipient's open play page without any refresh. These specs hold one player
# on their play page, send a message from a second browser, and watch the
# first page change by itself.
RSpec.describe "Messages arrive live", type: :system do
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let(:sender_user) { FactoryBot.create(:user) }
  let(:recipient_user) { FactoryBot.create(:user) }
  let!(:freedonia) { FactoryBot.create(:country, game: game, user: sender_user, number: 1, name: "Freedonia") }
  let!(:sylvania) { FactoryBot.create(:country, game: game, user: recipient_user, number: 2, name: "Sylvania") }

  # Turbo marks its stream source element `connected` once the subscription is
  # live. Broadcasting before that point races the browser and is dropped.
  def wait_for_subscription
    expect(page).to have_css("turbo-cable-stream-source[connected]", visible: :all)
  end

  before do
    # The gateway is a separate process holding a real Empire connection. What
    # is under test here is the page and the stream, so stand in for it.
    allow(EmpireGateway).to receive(:open_session)
      .and_return({ "id" => "sess-1", "phase" => "playing" })
    allow(EmpireGateway).to receive(:send_line)
  end

  it "delivers a telegram into the recipient's live transcript and unread count" do
    Capybara.using_session(:recipient) do
      sign_in_as(recipient_user)
      visit game_play_path(game)
      wait_for_subscription
      expect(page).to have_css("#messages-unread-count", text: "0")
    end

    Capybara.using_session(:sender) do
      sign_in_as(sender_user)
      visit game_messages_path(game)
      within(".pe-messages__compose") do
        fill_in "Country names, comma-separated", with: "Sylvania"
        fill_in "Body", with: "fall back to the capital"
        click_button "Send"
      end
    end

    # Back on the recipient's page, which never reloaded.
    Capybara.using_session(:recipient) do
      expect(page).to have_css("#messages-unread-count", text: "1")
      expect(page).to have_no_css(".pe-transcript__line--inform")
    end
  end

  it "delivers an announce to a country that is not the author" do
    Capybara.using_session(:recipient) do
      sign_in_as(recipient_user)
      visit game_play_path(game)
      wait_for_subscription
    end

    Capybara.using_session(:sender) do
      sign_in_as(sender_user)
      visit game_messages_path(game)
      within(".pe-messages__compose") do
        select "every country", from: "To"
        fill_in "Body", with: "meeting at dawn"
        click_button "Send"
      end
    end

    Capybara.using_session(:recipient) do
      expect(page).to have_css("#messages-unread-count", text: "1")
      expect(page).to have_no_css(".pe-transcript__line--inform")
    end
  end

  it "stops a blocked sender's later messages from arriving at all" do
    # The recipient's play page is open first, so the first message arrives
    # live and the blocked second has a contrast.
    Capybara.using_session(:recipient) do
      sign_in_as(recipient_user)
      visit game_play_path(game)
      wait_for_subscription
    end

    Capybara.using_session(:sender) do
      sign_in_as(sender_user)
      visit game_messages_path(game)
      within(".pe-messages__compose") do
        fill_in "Country names, comma-separated", with: "Sylvania"
        fill_in "Body", with: "first home"
        click_button "Send"
      end
    end

    Capybara.using_session(:recipient) do
      expect(page).to have_no_css(".pe-transcript__line--inform")
    end

    # The recipient blocks the sender from the messages page.
    Capybara.using_session(:recipient) do
      visit game_messages_path(game)
      expect(page).to have_no_text(sender_user.email_address)
      click_button("Block Freedonia's player")
      expect(page).to have_button("Unblock Freedonia's player")
    end

    # The sender tries again; nothing lands this time.
    Capybara.using_session(:sender) do
      visit game_messages_path(game)
      within(".pe-messages__compose") do
        fill_in "Country names, comma-separated", with: "Sylvania"
        fill_in "Body", with: "second wave"
        click_button "Send"
      end
    end

    # The recipient's inbox holds only the first message.
    Capybara.using_session(:recipient) do
      visit game_messages_path(game)
      expect(page).to have_text("first home")
      expect(page).to have_no_text("second wave")
    end
  end

  # R-113
  it "shows when a message was sent in the browser's own time zone" do
    MessageDealer.deliver(game: game, sender: freedonia, kind: "direct", body: "hello", to: [ sylvania ])
    sign_in_as(recipient_user)
    visit game_messages_path(game)

    time = find(".pe-messages__item time[data-controller='local-time']")
    expected = page.evaluate_script(<<~JS, time[:datetime])
      new Date(arguments[0]).toLocaleString(undefined, {
        year: "numeric", month: "short", day: "numeric", hour: "numeric", minute: "2-digit", timeZoneName: "short"
      })
    JS
    expect(time).to have_text(expected, exact: true)
  end
end
