require "rails_helper"

# R-25
RSpec.describe CountryClaim, type: :service do
  let(:game) { FactoryBot.create(:game, name: "alpha", set_up_at: Time.current) }
  let(:user) { FactoryBot.create(:user) }

  # Two unclaimed countries, out of number order in the database so a test can
  # tell "lowest number" apart from "whatever came back first".
  let!(:country_two) do
    FactoryBot.create(:country, game: game, user: nil, number: 2, name: "Country2",
                                capital_x: 6, capital_y: 26)
  end
  let!(:country_one) do
    FactoryBot.create(:country, game: game, user: nil, number: 1, name: "Country1",
                                capital_x: 32, capital_y: 12)
  end

  let(:deity_session) { { "id" => "deity-1" } }

  # What the gateway hands back for a command that printed nothing and left the
  # server at a command prompt.
  def finished(*texts)
    lines = texts.map { |text| { "kind" => "data", "runs" => [ { "text" => text } ] } }
    { "lines" => lines, "prompt" => { "type" => "command" } }
  end

  # Every line sent on the deity session, in order.
  let(:sent) { [] }

  before do
    allow(EmpireGateway).to receive(:open_session) do |country:, **|
      country == Game::DEITY_NAME ? deity_session : { "id" => "session-#{country}" }
    end
    allow(EmpireGateway).to receive(:close_session).and_return(true)
    allow(EmpireGateway).to receive(:run_command) do |line:, **|
      sent << line
      finished("Country name of Country1 (#1) changed from Country1 to Freedonia")
    end
  end

  def claim(name: "Freedonia", as: user)
    described_class.new(game: game, user: as, name: name).call
  end

  describe "#call" do
    it "gives out the lowest-numbered unclaimed country" do
      expect(claim.number).to eq(1)
    end

    it "records the player, the name and when it happened" do
      claim

      expect(country_one.reload).to have_attributes(
        user_id: user.id, name: "Freedonia", claimed_at: be_present
      )
    end

    it "renames the country on the server before writing the row" do
      claim

      expect(sent).to eq([ %(edit c 1 n "Freedonia") ])
    end

    # The name is the credential the gateway logs in with, so a claim that has
    # not been proved to work is not a claim.
    it "proves the new name can log in, using the country's own password" do
      expect(EmpireGateway).to receive(:open_session)
        .with(game: "alpha", country: "Freedonia", password: country_one.empire_password)
        .and_return({ "id" => "check-1" })

      claim
    end

    it "closes both the deity session and the one it checked with" do
      claim

      expect(EmpireGateway).to have_received(:close_session)
        .with(game: "alpha", session_id: "deity-1")
      expect(EmpireGateway).to have_received(:close_session)
        .with(game: "alpha", session_id: "session-Freedonia")
    end

    it "leaves the next player the next country" do
      claim
      other = FactoryBot.create(:user)

      expect(claim(name: "Ruritania", as: other).number).to eq(2)
    end

    it "trims a name that arrived with spaces around it" do
      expect(claim(name: "  Freedonia  ").name).to eq("Freedonia")
    end
  end

  describe "when it will not go through" do
    it "refuses a player who already has a country here" do
      claim

      expect { claim(name: "Ruritania") }
        .to raise_error(described_class::Error, /already have a country/)
    end

    it "refuses a game that has not been set up" do
      game.update!(set_up_at: nil)

      expect { claim }.to raise_error(described_class::Error, /not ready/)
    end

    it "says so when every country is taken" do
      [ country_one, country_two ].each { |c| c.update!(user: FactoryBot.create(:user)) }

      expect { claim }.to raise_error(described_class::NoCountryLeft, /has been taken/)
    end

    # Empire's own uniqueness check spans country 0, which the model's
    # game-scoped one cannot see.
    it "refuses the deity's name" do
      expect { claim(name: "POGO") }.to raise_error(described_class::NameRejected, /reserved/)
    end

    it "refuses a name another country in the game already has" do
      expect { claim(name: "Country2") }
        .to raise_error(described_class::NameRejected, /already been taken/)
    end

    it "refuses a name too long for Empire's 20-character field" do
      expect { claim(name: "A" * 20) }
        .to raise_error(described_class::NameRejected, /too long/)
    end

    it "refuses a name on the word lists, sending nothing to the server" do
      Word.create!(kind: :replaceable, word: "darn")

      expect { claim(name: "Darnland") }.to raise_error(described_class::NameRejected, /not allowed/)
      expect(sent).to be_empty
    end

    it "sends nothing to the server when the name fails on this side" do
      expect { claim(name: "Free-donia") }.to raise_error(described_class::NameRejected)

      expect(sent).to be_empty
    end
  end

  describe "when the server refuses the rename" do
    before do
      allow(EmpireGateway).to receive(:run_command) do |line:, **|
        sent << line
        finished("Country #0 is already called `Freedonia'",
                 "Usage: edit <l|s|p|u|n|c> <SECTS|SHIPS|PLANES|LANDS|NUKES|NATS> [<KEY> <VALUE>]...")
      end
    end

    it "passes the server's own reason along" do
      expect { claim }
        .to raise_error(described_class::NameRejected, /already called `Freedonia'/)
    end

    # The whole point of writing the row last: a failure leaves nothing
    # half-claimed for the player to be stuck with.
    it "leaves the country unclaimed" do
      expect { claim }.to raise_error(described_class::NameRejected)

      expect(country_one.reload).to have_attributes(
        user_id: nil, name: "Country1", claimed_at: nil
      )
    end
  end

  describe "when the renamed country cannot log in" do
    before do
      allow(EmpireGateway).to receive(:open_session) do |country:, **|
        raise EmpireGateway::Error, "login refused" unless country == Game::DEITY_NAME

        deity_session
      end
    end

    it "reports it rather than handing over a country nobody can play" do
      expect { claim }
        .to raise_error(described_class::NameRejected, /would not accept that name/)
    end

    it "leaves the country unclaimed" do
      expect { claim }.to raise_error(described_class::NameRejected)

      expect(country_one.reload.user_id).to be_nil
    end
  end
end
