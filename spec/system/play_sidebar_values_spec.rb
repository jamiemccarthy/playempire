require "rails_helper"

RSpec.describe "Play page sidebar values", type: :system do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia") }

  before do
    allow(EmpireGateway).to receive(:open_session)
      .and_return({ "id" => "sess-1", "phase" => "playing" })
    allow(EmpireGateway).to receive(:send_line)
  end

  def stub_nation(country_hash)
    allow(EmpireGateway).to receive(:nation)
      .and_return({ "country" => country_hash, "ships" => [], "planes" => [], "land" => [], "nukes" => [] })
  end

  # Content wider than its box shows as scrollWidth > clientWidth, whether the
  # overflow is hidden, ellipsized or clipped by a parent.
  def clipped_values
    page.evaluate_script(<<~JS)
      Array.from(document.querySelectorAll("#nation-pane .pe-nation__stat dd")).filter((dd) => {
        const box = dd.getBoundingClientRect()
        const sidebar = document.querySelector(".pe-shell__sidebar").getBoundingClientRect()
        return dd.scrollWidth > dd.clientWidth || box.right > sidebar.right
      }).map((dd) => dd.textContent)
    JS
  end

  # R-109
  it "never cuts off a long value in the Nation pane, with always-visible scrollbars" do
    stub_nation({ "money" => 123_456_789_012, "tech" => 1.0, "research" => 2.0, "education" => 3.0,
                  "happiness" => 4.0, "btu" => 1_234_567_890, "milreserve" => 98_765_432_100_123_456,
                  "login" => 0 })
    sign_in_as(user)
    visit game_play_path(game)

    expect(page).to have_css("#nation-pane .pe-nation__stat dd", text: "98,765,432,100,123,456")
    expect(clipped_values).to eq([])
    expect(page.evaluate_script(<<~JS)).to eq("stable")
      getComputedStyle(document.querySelector(".pe-shell__sidebar")).scrollbarGutter
    JS
  end

  # R-110
  it "shows the last login as relative text, then as a month and time past 36 hours, with the exact time in the title" do
    stub_nation({ "money" => 1, "login" => 5.minutes.ago.to_i })
    sign_in_as(user)
    visit game_play_path(game)

    login = "#nation-pane .pe-nation__stat time"
    expect(page).to have_css(login, text: "5 minutes ago")
    expect(page.find(login)[:title]).to match(/\d{4}/)
    expect(page.find(login)[:datetime]).to match(/\A\d{4}-\d\d-\d\dT/)

    stub_nation({ "money" => 1, "login" => 3.days.ago.to_i })
    visit game_play_path(game)
    expect(page).to have_css(login, text: /\A(Jan\.|Feb\.|March|April|May|June|July|Aug\.|Sept\.|Oct\.|Nov\.|Dec\.) \d{1,2} \d\d:\d\d\z/)
  end
end
