require "rails_helper"

# R-26
RSpec.describe CountryRename, type: :service do
  let(:game) { FactoryBot.create(:game, name: "alpha", set_up_at: Time.current) }
  let(:user) { FactoryBot.create(:user) }
  let(:country) do
    FactoryBot.create(:country, game: game, user: user, name: "Country1",
                                 capital_x: 32, capital_y: 12)
  end

  let(:deity_session) { { "id" => "deity-1" } }

  def finished(*texts)
    lines = texts.map { |text| { "kind" => "data", "runs" => [ { "text" => text } ] } }
    { "lines" => lines, "prompt" => { "type" => "command" } }
  end

  let(:sent) { [] }

  before do
    allow(EmpireGateway).to receive(:open_session) do |country:, **|
      country == Game::DEITY_NAME ? deity_session : { "id" => "session-#{country}" }
    end
    allow(EmpireGateway).to receive(:close_session).and_return(true)
    allow(EmpireGateway).to receive(:run_command) do |line:, **|
      sent << line
      finished("Country name of Country1 (##{country.number}) changed from Country1 to Freedonia")
    end
  end

  def rename(name: "Freedonia")
    described_class.new(country: country, name: name).call
  end

  describe "#call" do
    it "renames the country on the server before writing the row" do
      rename

      expect(sent).to eq([ %(edit c #{country.number} n "Freedonia") ])
    end

    it "updates the name and records when the free rename was used" do
      rename

      expect(country.reload).to have_attributes(name: "Freedonia", renamed_at: be_present)
    end

    it "proves the new name can log in" do
      expect(EmpireGateway).to receive(:open_session)
        .with(game: "alpha", country: "Freedonia", password: country.empire_password)
        .and_return({ "id" => "check-1" })

      rename
    end

    it "trims a name that arrived with spaces around it" do
      expect(rename(name: "  Freedonia  ").name).to eq("Freedonia")
    end
  end

  describe "when the free rename has already been used" do
    before { country.update!(renamed_at: 1.day.ago) }

    it "refuses, and sends nothing to the server" do
      expect { rename }.to raise_error(described_class::AlreadyUsed, /already used/)

      expect(sent).to be_empty
    end
  end

  describe "when it will not go through" do
    it "refuses a name on the word lists, sending nothing to the server" do
      Word.create!(kind: :replaceable, word: "darn")

      expect { rename(name: "Darnland") }.to raise_error(described_class::NameRejected, /not allowed/)
      expect(sent).to be_empty
    end

    it "refuses a name too long for Empire's 20-character field" do
      expect { rename(name: "A" * 20) }
        .to raise_error(described_class::NameRejected, /too long/)
    end

    it "refuses a name another country in the game already has" do
      FactoryBot.create(:country, game: game, user: nil, name: "Taken")

      expect { rename(name: "Taken") }
        .to raise_error(described_class::NameRejected, /already been taken/)
    end

    it "sends nothing to the server when the name fails on this side" do
      expect { rename(name: "Free-donia") }.to raise_error(described_class::NameRejected)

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

    it "passes the server's own reason along, and leaves the row untouched" do
      expect { rename }
        .to raise_error(described_class::NameRejected, /already called `Freedonia'/)

      expect(country.reload).to have_attributes(name: "Country1", renamed_at: nil)
    end
  end

  # Against replies recorded from a real game: what the deity's `edit`
  # prints, and whether the new name then logs in, are Empire's answers.
  context "from a real game" do
    def claimed(name, replies)
      FactoryBot.create(:country, game: game, user: user, name: name, number: replies.country_number(name))
    end

    it "renames the country to a name with a space, which then logs in" do
      replies = EmpireReplies.use(self, "country_rename/renamed") do |world|
        world.also_known_as("New Renamee", "Renamee")
      end
      renamee = claimed("Renamee", replies)

      described_class.new(country: renamee, name: "New Renamee").call

      expect(renamee.reload).to have_attributes(name: "New Renamee", renamed_at: be_present)
    end

    it "passes Empire's reason along when another country already has the name" do
      replies = EmpireReplies.use(self, "country_rename/name_taken") { |world| world.country("Squatter") }
      holdout = claimed("Holdout", replies)

      expect { described_class.new(country: holdout, name: "Squatter").call }
        .to raise_error(described_class::NameRejected, /Squatter/)
      expect(holdout.reload).to have_attributes(name: "Holdout", renamed_at: nil)
    end
  end

  describe "when the renamed country cannot log in" do
    before do
      allow(EmpireGateway).to receive(:open_session) do |country:, **|
        raise EmpireGateway::Error, "login refused" unless country == Game::DEITY_NAME

        deity_session
      end
    end

    it "reports it rather than leaving the row renamed under a name that cannot log in" do
      expect { rename }
        .to raise_error(described_class::NameRejected, /would not accept that name/)

      expect(country.reload).to have_attributes(name: "Country1", renamed_at: nil)
    end
  end
end
