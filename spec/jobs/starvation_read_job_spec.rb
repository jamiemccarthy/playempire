require "rails_helper"

RSpec.describe StarvationReadJob, type: :job do
  include ActionCable::TestHelper

  let(:game) do
    FactoryBot.create(:game, name: "alpha", status: "running", set_up_at: Time.current, turn: 42,
                             settings: { "uses_food" => true })
  end
  let(:country) { FactoryBot.create(:country, game: game, name: "Freedonia", number: 1) }
  let(:batch) { { "lines" => [ { "runs" => [ { "text" => "   4,2    m    100% will starve 3 people. 1 more food needed <b>" } ] } ] } }

  before do
    allow(EmpireGateway).to receive(:open_session).and_return({ "id" => "sess-1" })
    allow(EmpireGateway).to receive(:run_command).and_return(batch)
  end

  # R-100
  it "runs starvation on the player's own session and keeps the output with the turn" do
    described_class.perform_now(country)

    expect(EmpireGateway).to have_received(:open_session)
      .with(game: "alpha", country: "Freedonia", password: country.empire_password)
    expect(EmpireGateway).to have_received(:run_command)
      .with(game: "alpha", session_id: "sess-1", line: "starvation")
    expect(country.reload).to have_attributes(starvation_output: "   4,2    m    100% will starve 3 people. 1 more food needed <b>", starvation_turn: 42)
  end

  # Against replies recorded from a real game that uses food, so the stored
  # output is what Empire's `starvation` really prints.
  context "from a real game" do
    let(:fed) { FactoryBot.create(:country, game: game, name: "WellFed", number: 2) }
    let(:hungry) { FactoryBot.create(:country, game: game, name: "Hungry", number: 3) }

    # R-100
    it "keeps Empire's report of nothing starving, which the pane reads as nothing to warn about" do
      EmpireReplies.use(self, "starvation_read_job/nothing_starving") { |world| world.country("WellFed", "break") }

      described_class.perform_now(fed)

      expect(fed.reload.starvation_output).to include("No sector(s)")
      expect(fed).not_to be_starving
      expect(fed.starvation_turn).to eq(42)
    end

    # R-100
    it "keeps Empire's report of a sector that will starve, which the pane shows" do
      # The capital's food moved out to 2,0 leaves its people with none.
      EmpireReplies.use(self, "starvation_read_job/sector_starving") do |world|
        world.country("Hungry", "break", "move f 0,0 9999 jh")
      end

      described_class.perform_now(hungry)

      expect(hungry.reload).to be_starving
      expect(hungry.starvation_output).to match(/will starve/)
      pane = ApplicationController.render(partial: "plays/warnings", locals: { country: hungry })
      expect(pane).to include("will starve").and include('data-coordinate-x="0"')
    end
  end

  # Against a real game that doesn't use food (Empire's NOFOOD 1), set up the
  # same way as the starving one above: the capital's food moved out.
  context "from a real game that doesn't use food" do
    def unfed(name, settings:)
      game.update!(settings: settings)
      FactoryBot.create(:country, game: game, name: name, number: 4)
    end

    def warnings(country) = ApplicationController.render(partial: "plays/warnings", locals: { country: country })

    # R-100
    it "asks Empire nothing and reports nothing starving" do
      EmpireReplies.use(self, "starvation_read_job/no_food_game", world: { uses_food: false }) do |world|
        world.country("Unfed", "break", "move f 0,0 9999 jh")
      end
      country = unfed("Unfed", settings: {})

      described_class.perform_now(country)

      expect(country.reload).not_to be_starving
      expect(country.starvation_output).to be_nil
      expect(warnings(country)).to include("(none)")
    end

    # R-100
    it "reports nothing starving from Empire's own reply, even if the game's setting disagreed" do
      EmpireReplies.use(self, "starvation_read_job/no_food_game_read", world: { uses_food: false }) do |world|
        world.country("UnfedRead", "break", "move f 0,0 9999 jh")
      end
      country = unfed("UnfedRead", settings: { "uses_food" => true })

      described_class.perform_now(country)

      expect(country.reload.starvation_output).to include("No food is required in this game")
      expect(country).not_to be_starving
      expect(warnings(country)).to include("(none)")
      expect(warnings(country)).not_to include("will starve")
    end
  end

  # R-100
  it "never opens a deity session and never runs budget" do
    described_class.perform_now(country)

    expect(EmpireGateway).not_to have_received(:open_session).with(hash_including(deity: true))
    expect(EmpireGateway).not_to have_received(:run_command).with(hash_including(line: a_string_matching(/\Abud/)))
  end

  # R-100
  it "stays within the read limit: a second read inside the minimum interval does nothing" do
    described_class.perform_now(country)
    described_class.perform_now(country)

    expect(EmpireGateway).to have_received(:run_command).once

    country.update!(starvation_read_at: (described_class::MIN_INTERVAL + 1.second).ago)
    described_class.perform_now(country)

    expect(EmpireGateway).to have_received(:run_command).twice
  end

  # R-100
  it "reads nothing in a game that doesn't use food" do
    game.update!(settings: {})

    described_class.perform_now(country)

    expect(EmpireGateway).not_to have_received(:run_command)
  end

  # R-100
  it "reads nothing for a country nobody has claimed" do
    country.update!(user: nil)

    described_class.perform_now(country)

    expect(EmpireGateway).not_to have_received(:run_command)
  end

  # R-100
  it "keeps the earlier output when the gateway refuses" do
    country.update!(starvation_output: "old", starvation_turn: 41, starvation_read_at: 1.hour.ago)
    allow(EmpireGateway).to receive(:run_command).and_raise(EmpireGateway::AwaitingAnswer)

    described_class.perform_now(country)

    expect(country.reload).to have_attributes(starvation_output: "old", starvation_turn: 41)
  end

  # R-100
  it "refreshes the warnings pane on the country's stream, escaping the output" do
    described_class.perform_now(country)

    message = broadcasts(EmpireOutputBroadcast.stream_name(game: "alpha", country: "Freedonia")).join
    expect(message).to include("warnings-pane").and include("as of turn 42").and include("\\u0026lt;b\\u0026gt;")
  end

  # R-100
  it "is enqueued once per playing country when the turn advances, and not for unclaimed ones" do
    other = FactoryBot.create(:country, game: game, name: "Sylvania", number: 2)
    FactoryBot.create(:country, game: game, name: "Spare", number: 3, user: nil)
    game.update!(next_update_at: 1.minute.ago.change(usec: 0))
    refresher = GameStatusRefresher.new(game.reload)
    allow(DeitySession).to receive(:open).and_yield({ "id" => "d" })
    allow(refresher).to receive_messages(read_turn: 43, read_next_update: 8.minutes.from_now.utc)
    country

    expect { refresher.call }.to have_enqueued_job(described_class).exactly(2).times
    expect { refresher.call }.not_to have_enqueued_job(described_class)
    expect(other).to be_persisted
  end
end
