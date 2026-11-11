require "rails_helper"

RSpec.describe "The play page command field", type: :system do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia") }

  before do
    allow(EmpireGateway).to receive(:open_session)
      .and_return({ "id" => "sess-1", "phase" => "playing" })
    allow(EmpireGateway).to receive(:send_line)
  end

  def remember(sequence, line)
    Command.create!(game: game, country: country, sequence: sequence,
                    issued_at: Time.utc(2026, 9, 23, 10, 0, 0) + sequence.minutes, command: line,
                    output: Command.gzip(JSON.generate([])))
  end

  def open_play_page
    sign_in_as(user)
    visit game_play_path(game)
    expect(page).to have_field("command_line")
  end

  def active_id
    page.evaluate_script("document.activeElement && document.activeElement.id")
  end

  def wait_for_subscription
    expect(page).to have_css("turbo-cable-stream-source[connected]", visible: :all)
  end

  describe "command history" do
    before do
      remember(1, "census")
      remember(2, "move 5 5")
    end

    # R-92
    it "steps back through earlier commands with up and forward with down" do
      open_play_page
      field = find_field("command_line")

      field.send_keys(:up)
      expect(page).to have_field("command_line", with: "move 5 5")
      field.send_keys(:up)
      expect(page).to have_field("command_line", with: "census")
      field.send_keys(:up)
      expect(page).to have_field("command_line", with: "census")
      field.send_keys(:down)
      expect(page).to have_field("command_line", with: "move 5 5")
    end

    # R-92
    it "puts the cursor at the end of a recalled line" do
      open_play_page
      find_field("command_line").send_keys(:up, "x")

      expect(page).to have_field("command_line", with: "move 5 5x")
    end

    # R-92
    it "restores the line being typed when down goes past the newest" do
      open_play_page
      field = find_field("command_line")
      field.send_keys("nat")

      field.send_keys(:up, :up)
      expect(page).to have_field("command_line", with: "census")
      field.send_keys(:down, :down)

      expect(page).to have_field("command_line", with: "nat")
    end

    # R-92
    it "adds a command sent during the session but not an answer to a question" do
      open_play_page
      wait_for_subscription
      fill_in "command_line", with: "census"
      click_button "Send"
      expect(page).to have_field("command_line", with: "")

      EmpireOutputBroadcast.deliver(
        game: "alpha", country: "Freedonia",
        payload: { kind: "batch", lines: [], prompt: { type: "argument", text: "Country #: ", command: "move" } }
      )
      expect(page).to have_button("Answer")
      fill_in "command_line", with: "h"
      click_button "Answer"
      expect(page).to have_field("command_line", with: "")

      EmpireOutputBroadcast.deliver(
        game: "alpha", country: "Freedonia",
        payload: { kind: "batch", lines: [], prompt: { type: "command", minutes: 0, btus: 640 } }
      )
      expect(page).to have_button("Send")

      field = find_field("command_line")
      field.send_keys(:up)
      expect(page).to have_field("command_line", with: "census")
      field.send_keys(:up)
      expect(page).to have_field("command_line", with: "move 5 5")
    end

    # R-92
    it "does not add a line identical to the one before it" do
      open_play_page
      wait_for_subscription
      2.times do
        fill_in "command_line", with: "census"
        click_button "Send"
        expect(page).to have_field("command_line", with: "")
      end

      field = find_field("command_line")
      field.send_keys(:up, :up)
      expect(page).to have_field("command_line", with: "move 5 5")
    end
  end

  describe "keeping the keyboard" do
    # R-106
    it "types into the command field after a click elsewhere on the page" do
      open_play_page
      find("h1", text: "alpha").click
      page.send_keys("census")

      expect(page).to have_field("command_line", with: "census")
      expect(active_id).to eq("command_line")
    end

    # R-106
    it "types into the command field when a button holds focus" do
      open_play_page
      page.execute_script("document.querySelector('.pe-command input[type=submit]').focus()")

      page.send_keys("ab")

      expect(page).to have_field("command_line", with: "ab")
    end

    # R-106
    it "inserts at the cursor and handles Backspace and left and right" do
      open_play_page
      fill_in "command_line", with: "move"
      find("h1", text: "alpha").click

      page.send_keys(:left, :left, "X")
      expect(page).to have_field("command_line", with: "moXve")
      page.send_keys(:backspace, :backspace)
      expect(page).to have_field("command_line", with: "mve")
      page.send_keys(:right, "Y")
      expect(page).to have_field("command_line", with: "mvYe")
    end

    # R-106
    it "steps through history with up and down after a click elsewhere" do
      remember(1, "census")
      open_play_page
      find("h1", text: "alpha").click

      page.send_keys(:up)
      expect(page).to have_field("command_line", with: "census")
      page.send_keys(:down)
      expect(page).to have_field("command_line", with: "")
    end

    # R-106
    it "leaves Space on a focused button alone" do
      open_play_page
      page.execute_script("document.querySelector('.pe-command input[type=submit]').focus()")

      page.send_keys(" ")

      expect(page).to have_field("command_line", with: "")
    end

    # R-106
    it "leaves a key alone when another text field holds focus" do
      open_play_page
      page.execute_script(<<~JS)
        const box = document.createElement("textarea")
        box.id = "elsewhere"
        document.body.appendChild(box)
        box.focus()
      JS

      page.send_keys("hi")

      expect(page).to have_field("elsewhere", with: "hi")
      expect(page).to have_field("command_line", with: "")
    end

    # R-106
    it "leaves keys alone while a modal dialog is open" do
      open_play_page
      within(page.find("h4", text: /messages/i).ancestor("section")) do
        click_button "Open"
      end
      expect(page).to have_css("dialog:modal")

      page.send_keys("zz")

      expect(page).to have_field("command_line", with: "")
    end

    # R-106
    it "leaves Ctrl and Meta combinations alone" do
      open_play_page
      find("h1", text: "alpha").click

      page.send_keys([ :control, "a" ])
      page.send_keys([ :meta, "k" ])

      expect(page).to have_field("command_line", with: "")
    end

    # R-106
    it "moves to the command field on Tab when nothing has focus" do
      open_play_page
      page.execute_script("document.activeElement.blur()")

      page.send_keys(:tab)

      expect(active_id).to eq("command_line")
    end
  end

  describe "links in the transcript" do
    def put_transcript_line(text)
      html = ApplicationController.helpers.empire_output({ kind: "batch", lines: [ { runs: [ { text: text } ] } ] })
      page.execute_script("document.querySelector('#empire-transcript').insertAdjacentHTML('beforeend', arguments[0])", html)
    end

    # R-120
    it "puts read in the command field from Empire's new-telegram notice, without sending it" do
      open_play_page
      put_transcript_line("You have a new telegram waiting ...")

      find("#empire-transcript button.pe-transcript__link", text: "new telegram").click

      expect(page).to have_field("command_line", with: "read")
      expect(EmpireGateway).not_to have_received(:send_line)
    end

    # R-120
    it "opens the Messages pane from its name" do
      open_play_page
      put_transcript_line("Not sent. Messages to other countries are sent and read in the Messages pane.")

      find("#empire-transcript button.pe-transcript__link", text: "Messages pane").click

      expect(page).to have_css("dialog[aria-label='Message log'][open]")
    end
  end
end
