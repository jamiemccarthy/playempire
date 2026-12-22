require "rails_helper"

RSpec.describe "Account", type: :request do
  let(:user) { FactoryBot.create(:user, display_name: nil) }

  def sign_in
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  def set_name(name)
    patch account_path, params: { user: { display_name: name } }
  end

  before { sign_in }

  # R-116
  describe "the display name" do
    it "is set once by the player" do
      set_name("  Admiral   Ada ")

      expect(response).to redirect_to(account_path)
      expect(user.reload.display_name).to eq("Admiral Ada")
    end

    it "can't be changed by the player once set" do
      set_name("Admiral Ada")
      set_name("Someone Else")

      expect(flash[:alert]).to include("Ask an admin")
      expect(user.reload.display_name).to eq("Admiral Ada")
    end

    it "is refused when another player has it in any case, and keeps the field open" do
      FactoryBot.create(:user, display_name: "Admiral Ada")

      set_name("admiral ada")

      expect(response).to have_http_status(:unprocessable_content)
      expect(user.reload.display_name).to be_nil
      expect(response.body).to include("has already been taken")
    end

    it "is refused when blank, malformed, reserved, or caught by the word lists" do
      Word.create!(kind: :replaceable, word: "darn")

      too_long = "a" * (User::DISPLAY_NAME_LENGTH.max + 1)
      [ "", "x", "1Ada", "Ada_Lovelace", "Ada-L", "Ad\u00e1", too_long, "Pogo", "darn it", "Mr Darn2" ].each do |name|
        set_name(name)
        expect(response).to have_http_status(:unprocessable_content), "accepted #{name.inspect}"
      end
      expect(user.reload.display_name).to be_nil
    end

    it "doesn't stop a user from saving when a word list later catches their name" do
      set_name("Darnell")
      Word.create!(kind: :replaceable, word: "darn")

      expect(user.reload.update(mask_language: false)).to be(true)
    end
  end

  # R-116
  it "shows how many games the player has started, finished and won" do
    won = FactoryBot.create(:game, name: "victory", status: "finished", finished_at: 1.day.ago,
                                   standings: [ { "number" => 1, "sectors" => 40 }, { "number" => 2, "sectors" => 12 } ])
    tied = FactoryBot.create(:game, name: "tied", status: "finished", finished_at: 1.day.ago,
                                    standings: [ { "number" => 1, "sectors" => 20 }, { "number" => 2, "sectors" => 20 } ])
    running = FactoryBot.create(:game, name: "running")
    FactoryBot.create(:country, game: won, user: user, number: 1, name: "Freedonia")
    FactoryBot.create(:country, game: tied, user: user, number: 1, name: "Freedonia")
    FactoryBot.create(:country, game: running, user: user, number: 3, name: "Freedonia")

    get account_path

    expect(user.games_started_count).to eq(3)
    expect(user.games_finished_count).to eq(2)
    expect(user.games_won_count).to eq(1)
    expect(response.body).to match(%r{Games started</dt><dd>3</dd>.*Games finished</dt><dd>2</dd>.*Games won</dt><dd>1</dd>}m)
  end
end
