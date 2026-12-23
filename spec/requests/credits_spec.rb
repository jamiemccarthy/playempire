require "rails_helper"

RSpec.describe "Credits", type: :request do
  # R-172
  describe "GET /credits" do
    it "names Empire's authors, the version played here, its source and its license, signed out" do
      get credits_path

      expect(response).to have_http_status(:ok)
      page = Capybara.string(response.body)
      expect(page).to have_css("h1", text: "Credits and history")
      [ "Peter Langston", "Dave Pare", "Jeff Bailey", "Thomas Ruschak", "Ken Stevens", "Steve McClure",
        "Markus Armbruster" ].each { |author| expect(page).to have_css(".pe-credits__history strong", text: author) }
      expect(page).to have_text("Wolfpack Empire 4.4.1")
      expect(page).to have_link(href: "https://github.com/jamiemccarthy/empserver-docker")
      expect(page).to have_link("GNU General Public License", href: "https://www.gnu.org/licenses/gpl-3.0.html")
      expect(page).to have_text("The rest is not offered under any license.", normalize_ws: true)
    end

    it "opens every link to another site in a new tab" do
      get credits_path

      outside = Capybara.string(response.body).all("main a[href^='http']")
      expect(outside).not_to be_empty
      expect(outside.map { |link| link[:target] }).to all(eq("_blank"))
    end
  end

  # R-172
  describe "the footer" do
    it "links to the credits from the games list, the forum and the account page" do
      user = FactoryBot.create(:user)
      post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }

      [ games_path, forum_categories_path, account_path ].each do |path|
        get path
        expect(Capybara.string(response.body)).to have_css("footer.pe-footer a[href='#{credits_path}']"), path
      end
    end
  end

  # R-172
  it "is linked from the manual's front page, between its title and the search field" do
    get manual_path

    title, link, search = [ "<h1>Empire Manual</h1>", %(href="#{credits_path}"), %(id="manual-search") ]
      .map { |text| response.body.index(text) }
    expect(link).to be_between(title, search)
  end
end
