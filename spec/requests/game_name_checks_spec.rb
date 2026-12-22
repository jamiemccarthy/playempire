require "rails_helper"

# R-154
RSpec.describe "Checking a new game's name", type: :request do
  def problem(name)
    get game_name_check_path, params: { name: name }
    expect(response).to have_http_status(:ok)
    response.parsed_body.fetch("problem")
  end

  it "sends a signed-out visitor to sign in" do
    get game_name_check_path, params: { name: "winter" }

    expect(response).to redirect_to(new_session_path)
  end

  context "when signed in" do
    before do
      user = FactoryBot.create(:user)
      post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
    end

    it "finds nothing wrong with a name a game could take" do
      expect(problem("winter-war-2")).to be_nil
    end

    it "gives each reason a name would be refused" do
      FactoryBot.create(:game, name: "taken")
      Word.create!(kind: :serious, word: "bastard")

      [ "Winter", "winter war", "-winter", "winter_war" ].each do |name|
        expect(problem(name)).to eq("Name can only have lowercase letters, digits and hyphens, " \
                                    "and must start with a letter or digit.")
      end
      expect(problem("abc")).to eq("Name is too short (minimum is 4 characters).")
      expect(problem("a" * 31)).to eq("Name is too long (maximum is 30 characters).")
      expect(problem("sys-admin")).to eq("Name is reserved. Choose a different one.")
      expect(problem("the-bastard-war")).to eq("Name is not allowed. Choose a different one.")
      expect(problem("taken")).to eq("Name has already been taken.")
      expect(problem("")).to eq("Name can't be blank.")
    end

    it "creates nothing" do
      expect { problem("winter-war") }.not_to change(Game, :count)
    end
  end
end
