require "rails_helper"

RSpec.describe "The games list and game page", type: :system do
  let(:user) { FactoryBot.create(:user) }

  # R-170
  describe "as a game starts" do
    let(:starts_at) { Time.utc(2030, 1, 7, 15) }
    let!(:game) do
      FactoryBot.create(:game, name: "play-nice", status: "pending", set_up_at: Time.current, starts_at: starts_at)
    end

    before do
      FactoryBot.create(:country, game: game, user: nil, number: 1, name: "Country1")
      sign_in_as(user)
      install_fake_clock(at: starts_at - 5.seconds)
      visit games_path
    end

    it "counts down, says it's starting, and moves the game to Running once it has started" do
      expect(page).to have_text("Starts 5s")

      advance_fake_clock(5)
      expect(page).to have_text("Starting…")
      expect(page).to have_no_text("Starts")

      # Still pending on the first refresh, so it takes a second one.
      page.execute_script("document.querySelector('.pe-games').dataset.old = '1'")
      advance_fake_clock(10)
      expect(page).to have_css(".pe-games:not([data-old])")
      expect(page).to have_text("Starting…")

      game.update!(status: "running")
      advance_fake_clock(10)
      expect(page).to have_css("h2", text: /\ARunning\z/i)
      expect(page).to have_no_text(/Starting/i)
    end

    it "doesn't refresh over a country name being typed" do
      fill_in "country name", with: "Freedonia"
      game.update!(status: "running")
      advance_fake_clock(30)
      expect(page).to have_text("Starting…")
      expect(page).to have_field("country name", with: "Freedonia")

      fill_in "country name", with: ""
      advance_fake_clock(10)
      expect(page).to have_css("h2", text: /\ARunning\z/i)
    end

    it "stops after 3 refreshes of a game that still hasn't started" do
      page.execute_script("window.visits = 0; addEventListener('turbo:visit', () => window.visits++)")
      advance_fake_clock(5)

      3.times do |i|
        page.execute_script("document.querySelector('.pe-games').dataset.old = '1'")
        advance_fake_clock(9)
        expect(page.evaluate_script("window.visits")).to eq(i)
        advance_fake_clock(1)
        expect(page).to have_css(".pe-games:not([data-old])")
        expect(page).to have_text("Starting…")
      end
      advance_fake_clock(120)

      expect(page.evaluate_script("window.visits")).to eq(3)
    end
  end

  it "shows the Play button's text in the roster in the button's own color" do
    game = FactoryBot.create(:game, name: "play-nice", status: "running", set_up_at: Time.current)
    FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia")
    sign_in_as(user)
    visit game_path(game)

    text, background = find(".pe-table a", text: /play/i).style("color", "background-color").values
    expect(text).not_to eq(background)
  end
end
