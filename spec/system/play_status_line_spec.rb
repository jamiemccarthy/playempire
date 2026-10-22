require "rails_helper"

RSpec.describe "The command status line", type: :system do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia") }

  before do
    allow(EmpireGateway).to receive(:open_session)
      .and_return({ "id" => "sess-1", "phase" => "playing" })
    allow(EmpireGateway).to receive(:send_line)
  end

  # R-112
  it "shows a refusal beside the command field, replaces it with the next, and clears it when a command is sent" do
    sign_in_as(user)
    visit game_play_path(game)
    expect(page).to have_css("turbo-cable-stream-source[connected]", visible: :all)

    EmpireOutputBroadcast.refusal(game: "alpha", country: "Freedonia", text: "First refusal.")
    expect(page).to have_css("#command-status[role=status]", text: "First refusal.")
    expect(page).to have_no_css("#empire-transcript", text: "First refusal.")

    EmpireOutputBroadcast.refusal(game: "alpha", country: "Freedonia", text: "Second refusal.")
    expect(page).to have_css("#command-status", text: "Second refusal.")
    expect(page).to have_no_css("#command-status", text: "First refusal.")

    fill_in "command_line", with: "census"
    click_button "Send"
    expect(page).to have_css("#empire-transcript", text: "> census")
    expect(page).to have_css("#command-status", exact_text: "")
  end
end
