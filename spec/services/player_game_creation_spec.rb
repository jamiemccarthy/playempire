require "rails_helper"

RSpec.describe PlayerGameCreation, type: :service do
  let(:user) { FactoryBot.create(:user) }

  def options(**overrides)
    GameOptions.new(name: "mine-#{SecureRandom.hex(3)}", starts_at: 1.hour.from_now, **overrides)
  end

  def create(**overrides)
    described_class.new(user: user, options: options(**overrides)).call
  end

  def refusal(**overrides)
    create(**overrides)
    nil
  rescue PlayerGameCreation::Refused => e
    e.message
  end

  # R-141
  describe "bounds on the player's choices" do
    {
      num_countries: [ 20, 21 ],
      update_minutes: [ 10, 9 ],
      etu_per_update: [ 1000, 1001 ],
      max_btus: [ 10_000, 10_001 ],
      reminder_offset_minutes: [ 10_080, 10_081 ]
    }.each do |attr, (inside, outside)|
      it "accepts #{attr} #{inside} and refuses #{outside}" do
        base = attr == :num_countries ? { world_x: 128, world_y: 128 } : {}

        expect(refusal(**base, attr => inside)).to be_nil
        expect(refusal(**base, attr => outside)).to include("from #{PlayerGameCreation::BOUNDS.fetch(attr).min} to")
      end
    end

    it "refuses an update every more than a week" do
      expect(refusal(update_minutes: 10_081)).to include("Minutes between updates must be from 10 to 10080")
    end

    it "accepts a 128×128 world and refuses one wider or taller" do
      expect(refusal(world_x: 128, world_y: 128)).to be_nil
      expect(refusal(world_x: 130, world_y: 64)).to include("World width must be from 16 to 128")
      expect(refusal(world_x: 64, world_y: 130)).to include("World height must be from 16 to 128")
    end

    it "refuses a world narrower than 16" do
      expect(refusal(world_x: 14, world_y: 128, num_countries: 1)).to include("World width must be from 16")
    end

    it "accepts sides of different lengths, up to one twice the other" do
      expect(refusal(world_x: 64, world_y: 32)).to be_nil
      user.update!(max_pending_or_running_games: 5)
      expect(refusal(world_x: 32, world_y: 64, num_countries: 4)).to be_nil
      expect(refusal(world_x: 66, world_y: 32)).to include("must be within a factor of 2 of each other (got 66\u00d732)")
      expect(refusal(world_x: 32, world_y: 66, num_countries: 4)).to include("must be within a factor of 2 of each other")
    end

    it "accepts 10 to 1000 sectors per country and refuses more or fewer" do
      user.update!(max_pending_or_running_games: 5)
      expect(refusal(sectors_per_country: 10)).to be_nil
      expect(refusal(sectors_per_country: 9, islands_per_country: 0)).to include("Sectors per country must be from 10 to 1000")
      expect(refusal(world_x: 128, world_y: 128, num_countries: 2, sectors_per_country: 1000)).to be_nil
      expect(refusal(world_x: 128, world_y: 128, num_countries: 2, sectors_per_country: 1001))
        .to include("Sectors per country must be from 10 to 1000")
    end

    it "refuses more land than fits the world, and says how much does" do
      largest = WorldLand.new(world_x: 64, world_y: 32, num_countries: 10).largest_per_country

      crowded = { world_x: 64, world_y: 32, num_countries: 10 }
      expect(refusal(**crowded, sectors_per_country: largest)).to be_nil
      expect(refusal(**crowded, sectors_per_country: largest + 1))
        .to include("A 64\u00d732 world with 10 countries has room for at most #{largest} sectors of land per country")
      # Six islands of one sector need more shore than two of two.
      expect(refusal(**crowded, sectors_per_country: largest, islands_per_country: 6, island_size: 1))
        .to include("has room for at most #{largest - 14} sectors of land per country")
    end

    it "bounds the mountains, the coasts and the small islands" do
      user.update!(max_pending_or_running_games: 5)
      roomy = { world_x: 128, world_y: 128, num_countries: 2, sectors_per_country: 100 }
      expect(refusal(**roomy, mountain_percent: 30, coast_percent: 50, islands_per_country: 6, island_size: 10)).to be_nil
      expect(refusal(**roomy, mountain_percent: 0, coast_percent: 0, islands_per_country: 0, island_size: 1)).to be_nil
      expect(refusal(**roomy, mountain_percent: 31, coast_percent: 51, islands_per_country: 7, island_size: 11))
        .to include("Mountains must be from 0 to 30", "Jagged coasts must be from 0 to 50",
                    "Small islands per country must be from 0 to 6", "Sectors per small island must be from 1 to 10")
    end

    it "refuses a blank start, and one in the last hour, which GameOptions stores blank" do
      expect(refusal(starts_at: nil)).to include("The start time must be at least 10 minutes from now")
      expect(refusal(starts_at: 30.minutes.ago)).to include("The start time must be at least 10 minutes from now")
    end

    it "refuses a start sooner than PlayerGameCreation::EARLIEST_START, less the clock slack" do
      earliest = PlayerGameCreation::EARLIEST_START - PlayerGameCreation::START_CLOCK_SLACK

      expect(refusal(starts_at: PlayerGameCreation::EARLIEST_START.from_now)).to be_nil
      expect(refusal(starts_at: earliest.from_now + 1.second)).to be_nil
      expect(refusal(starts_at: earliest.from_now - 1.second)).to include("at least 10 minutes from now")
    end

    it "refuses a start more than PlayerGameCreation::LATEST_START away" do
      expect(refusal(starts_at: PlayerGameCreation::LATEST_START.from_now - 1.minute)).to be_nil
      expect(refusal(starts_at: PlayerGameCreation::LATEST_START.from_now + 1.minute)).to include("start time")
    end
  end

  # R-142
  describe "the player's own cap" do
    it "refuses a third pending or running game at the default of 2" do
      create
      create

      expect(refusal).to include("You already have 2 games pending or running, which is your limit")
    end

    it "counts pending and running games, and not stopped or finished ones" do
      FactoryBot.create(:game, created_by: user, status: "running")
      FactoryBot.create(:game, created_by: user, status: "stopped", status_before_stop: "running")
      FactoryBot.create(:game, created_by: user, status: "finished", finished_at: Time.current)

      expect(refusal).to be_nil
      expect(refusal).to include("You already have 2 games")
    end

    it "allows a third once the user's column is raised to 3" do
      user.update!(max_pending_or_running_games: 3)
      2.times { FactoryBot.create(:game, created_by: user, status: "running") }

      expect(refusal).to be_nil
    end

    it "doesn't count another player's games" do
      other = FactoryBot.create(:user)
      2.times { FactoryBot.create(:game, created_by: other, status: "running") }

      expect(refusal).to be_nil
    end
  end

  # R-143
  describe "the site's cap" do
    it "refuses a game once Game::MAX_PENDING_OR_RUNNING_GAMES are pending or running" do
      stub_const("Game::MAX_PENDING_OR_RUNNING_GAMES", 2)
      FactoryBot.create(:game, status: "pending")
      FactoryBot.create(:game, status: "running")
      FactoryBot.create(:game, status: "finished", finished_at: Time.current)

      expect(refusal).to eq("The server is full right now. Try again when a game finishes.")
    end
  end

  # R-144
  describe "the daily limit" do
    it "refuses a creation once Game::PLAYER_CREATIONS_PER_DAY were made in 24 hours, ended or not" do
      stub_const("Game::PLAYER_CREATIONS_PER_DAY", 2)
      FactoryBot.create(:game, created_by: user, status: "finished", finished_at: Time.current)
      FactoryBot.create(:game, created_by: user, status: "finished", finished_at: Time.current)
      FactoryBot.create(:game, created_by: user, status: "finished", finished_at: Time.current,
                               created_at: 25.hours.ago)

      expect(refusal).to include("You've created 2 games in the last day")
    end
  end

  describe "the outcome" do
    include ActiveJob::TestHelper

    it "creates no game and queues no job when refused" do
      expect {
        expect { create(num_countries: 21) }.to raise_error(PlayerGameCreation::Refused)
      }.not_to change(Game, :count)
      expect(GameProvisionJob).not_to have_been_enqueued
    end

    it "creates a pending game recording the player as creator, and queues provisioning" do
      game = create

      expect(game).to be_pending
      expect(game.created_by).to eq(user)
      expect(GameProvisionJob).to have_been_enqueued.with(game, kind_of(Hash))
    end
  end
end
