require "rails_helper"

RSpec.describe "CommandHelp in sanctuary", type: :request do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha", set_up_at: Time.current) }
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia") }

  before { post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" } }

  def help_for(input)
    get "/games/alpha/command_help", params: { input: input }
    JSON.parse(response.body)
  end

  # R-111
  describe "a word that only works after leaving sanctuary" do
    it "says to type break, and still reports no match" do
      body = help_for("map")

      expect(body["error"]).to eq("no match")
      expect(body["hint"]).to eq('"map" works once you leave sanctuary. Type "break" to start playing.')
    end

    it "hints for an abbreviation of such a command" do
      expect(help_for("mov")["hint"]).to include('"mov" works once you leave sanctuary')
    end

    it "gives no hint after the country has broken sanctuary" do
      country.update!(broke_sanctuary_at: Time.current)

      expect(help_for("map")).not_to have_key("hint")
      expect(help_for("map")["command"]).to eq("map")
    end

    it "gives no hint for a word that is no command at all" do
      body = help_for("comtch")

      expect(body["error"]).to eq("no match")
      expect(body).not_to have_key("hint")
    end

    it "gives no hint for a command sanctuary can already use" do
      expect(help_for("break")["command"]).to eq("break")
      expect(help_for("break")).not_to have_key("hint")
    end

    it "gives no hint for an ambiguous prefix" do
      expect(help_for("c")).not_to have_key("hint")
    end
  end
end
