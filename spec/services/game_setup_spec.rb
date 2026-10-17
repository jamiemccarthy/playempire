require "rails_helper"

# R-23
RSpec.describe GameSetup, type: :service do
  let(:game) { FactoryBot.create(:game, status: "pending") }

  # What the gateway says when a command finished and the server is back at a
  # command prompt.
  def finished(printed: [], discarded: nil)
    { "lines" => printed, "prompt" => { "type" => "command" }, "discarded" => discarded }
  end

  # What the gateway says when the command stopped mid-way to ask something.
  def asked_a_question
    { "lines" => [], "prompt" => { "type" => "argument", "text" => "Are you sure? " } }
  end

  # The deity session the setup opens first. Country sessions get their own
  # ids, so a test can tell which one was closed.
  let(:deity_session) { { "id" => "deity-1", "country" => "POGO" } }

  # Every deity command the setup sent, in order.
  let(:lines) { [] }

  before do
    allow(EmpireGateway).to receive(:capitals).and_return([
      { "number" => 1, "x" => 32, "y" => 12 },
      { "number" => 2, "x" => 6, "y" => 26 }
    ])
    allow(EmpireGateway).to receive(:open_session) do |country:, **|
      country == Game::DEITY_NAME ? deity_session : { "id" => "session-#{country}" }
    end
    allow(EmpireGateway).to receive(:close_session).and_return(true)
    allow(EmpireGateway).to receive(:run_command) do |line:, **|
      lines << line
      finished
    end
  end

  describe "#call" do
    it "creates one country per capital, at the coordinates fairland chose" do
      described_class.new(game).call

      expect(game.countries.order(:number).pluck(:number, :capital_x, :capital_y))
        .to eq([ [ 1, 32, 12 ], [ 2, 6, 26 ] ])
    end

    it "leaves the new countries unclaimed, for a player to take later" do
      described_class.new(game).call

      expect(game.countries.pluck(:user_id)).to all(be_nil)
      expect(game.countries.map(&:claimed?)).to all(be(false))
    end

    it "gives each country its own password" do
      described_class.new(game).call

      passwords = game.countries.map(&:empire_password)
      expect(passwords.uniq.size).to eq(2)
      expect(passwords).to all(have_attributes(length: Country::EMPIRE_PASSWORD_LENGTH))
    end

    it "replaces the deity password Empire compiles in" do
      described_class.new(game).call

      expect(game.reload.deity_password).to be_present
      expect(game.deity_password).not_to eq(Game::DEITY_STARTING_PASSWORD)
      expect(EmpireGateway).to have_received(:run_command)
        .with(hash_including(line: "edit c 0 r #{game.deity_password}"))
    end

    it "logs in as POGO with Empire's default password the first time" do
      described_class.new(game).call

      expect(EmpireGateway).to have_received(:open_session)
        .with(hash_including(country: "POGO", password: Game::DEITY_STARTING_PASSWORD, deity: true))
    end

    it "logs in as POGO with the replacement once there is one" do
      game.update!(deity_password: "already-rotated")

      described_class.new(game).call

      expect(EmpireGateway).to have_received(:open_session)
        .with(hash_including(country: "POGO", password: "already-rotated", deity: true))
    end

    it "adds each country and places its capital, in that order" do
      described_class.new(game).call

      country = game.countries.find_by(number: 1)
      expect(lines).to include("add 1 #{country.name} #{country.empire_password} p")
      expect(lines.index("add 1 #{country.name} #{country.empire_password} p"))
        .to be < lines.index("newcap 1 32,12")
    end

    it "marks the game set up and running" do
      described_class.new(game).call

      expect(game.reload).to be_set_up
      expect(game.status).to eq("running")
    end

    describe "a game whose start is in the future" do
      include ActiveJob::TestHelper

      let(:starts_at) { 3.days.from_now.change(usec: 0) }
      let(:game) do
        FactoryBot.create(:game, status: "pending", starts_at: starts_at, reminder_offset_minutes: 1440)
      end

      it "stays pending and schedules the start job for starts_at" do
        expect { described_class.new(game).call }
          .to have_enqueued_job(GameStartJob).with(game).at(starts_at)

        expect(game.reload.status).to eq("pending")
        expect(game).to be_set_up
      end

      it "schedules the reminder job reminder_offset_minutes before starts_at" do
        expect { described_class.new(game).call }
          .to have_enqueued_job(GameReminderJob).with(game).at(starts_at - 1440.minutes)
      end

      it "schedules no reminder when its time has already passed" do
        game.update!(reminder_offset_minutes: 5 * 24 * 60)

        expect { described_class.new(game).call }.not_to have_enqueued_job(GameReminderJob)
      end
    end

    it "closes the deity session afterwards" do
      described_class.new(game).call

      expect(EmpireGateway).to have_received(:close_session)
        .with(hash_including(session_id: "deity-1"))
    end

    it "refuses to run twice" do
      described_class.new(game).call

      expect { described_class.new(game.reload).call }
        .to raise_error(described_class::Error, /already been set up/)
    end

    it "raises when the gateway has no capital plan for this game" do
      allow(EmpireGateway).to receive(:capitals).and_return([])

      expect { described_class.new(game).call }
        .to raise_error(described_class::Error, /no capital plan/)
    end

    it "reports the question when a command stops to ask one" do
      allow(EmpireGateway).to receive(:run_command).and_return(asked_a_question)

      expect { described_class.new(game).call }
        .to raise_error(described_class::Interrupted, /Are you sure/)
    end

    it "keeps the password out of the message when a command stops to ask" do
      allow(EmpireGateway).to receive(:run_command).and_return(asked_a_question)

      described_class.new(game).call
    rescue described_class::Interrupted => e
      expect(e.message).to include("<password>")
      expect(e.message).not_to include(game.reload.deity_password)
    end

    it "accepts a command whose output the gateway discarded" do
      allow(EmpireGateway).to receive(:run_command).and_return(finished(discarded: "password"))

      expect { described_class.new(game).call }.not_to raise_error
    end

    it "logs in as each country to confirm the stored password works" do
      described_class.new(game).call

      game.countries.each do |country|
        expect(EmpireGateway).to have_received(:open_session)
          .with(hash_including(country: country.name, password: country.empire_password))
      end
    end

    it "fails loudly when a country it created cannot log in" do
      allow(EmpireGateway).to receive(:open_session) do |country:, **|
        raise EmpireGateway::Error, "login refused" unless country == "POGO"

        deity_session
      end

      expect { described_class.new(game).call }
        .to raise_error(described_class::Error, /cannot log in/)
    end

    it "does not mark the game set up when verification fails" do
      allow(EmpireGateway).to receive(:open_session) do |country:, **|
        raise EmpireGateway::Error, "login refused" unless country == "POGO"

        deity_session
      end

      expect { described_class.new(game).call }.to raise_error(described_class::Error)
      expect(game.reload).not_to be_set_up
    end

    describe "run again after a partial setup" do
      it "does not add a country it already created" do
        game.countries.create!(number: 1, name: "Country1", capital_x: 32, capital_y: 12)

        described_class.new(game).call

        expect(lines.grep(/\Aadd 1 /)).to be_empty
        expect(game.countries.count).to eq(2)
      end

      it "does not replace a deity password it already replaced" do
        game.update!(deity_password: "already-rotated")

        described_class.new(game).call

        expect(lines.grep(/\Aedit c 0 r/)).to be_empty
      end
    end
  end
end
