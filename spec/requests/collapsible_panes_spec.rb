require "rails_helper"

# R-171
RSpec.describe "The play page's collapsed panes cookie", type: :request do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha", status: "running") }

  before do
    FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia")
    allow(EmpireGateway).to receive(:open_session).and_return({ "id" => "sess-1", "phase" => "playing" })
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  def collapsed_for(cookie)
    cookies[:collapsed_panes] = cookie if cookie
    get game_play_path(game)
    page = Nokogiri::HTML(response.body)
    [ page.at_css(".pe-shell")["data-collapsed"], page.css(".pe-pane-toggle").map(&:text) ]
  end

  it "has the server draw the page with those panes already collapsed, and renews the cookie" do
    expect(collapsed_for("map.sidebar")).to eq([ "map sidebar", %w[[+] [+] [-]] ])
    expect(response.headers["Set-Cookie"].to_s).to match(/collapsed_panes=map\.sidebar;.*expires=/i)
  end

  it "draws every pane open without one, and ignores names it doesn't know" do
    expect(collapsed_for(nil)).to eq([ "", %w[[-] [-] [-]] ])
    expect(response.headers["Set-Cookie"].to_s).not_to include("collapsed_panes")
    expect(collapsed_for("transcript.map")).to eq([ "map", %w[[-] [+] [-]] ])
  end
end
