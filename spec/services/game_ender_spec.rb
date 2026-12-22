require "rails_helper"
require_relative "../../gateway/lib/empire"
require_relative "../gateway/support/fixture_xdump_runner"

RSpec.describe GameEnder, type: :service do
  let(:game) { FactoryBot.create(:game, name: "alpha", status: "running") }

  # The nat table as the gateway's /world endpoint sends it: real captured
  # `xdump nat *` output (POGO, Freedonia active, Sylvania in sanctuary, each
  # with a fake password) run through the gateway's decoder, then through
  # JSON the way it crosses to Rails.
  let(:decoded_nat) do
    catalog = Empire::Xdump::Catalog.new { |command| FixtureXdumpRunner.new.call(command) }
    dump = Empire::Xdump::Parser.parse(FixtureXdumpRunner.new.call("xdump nat *"))
    JSON.parse(JSON.generate(Empire::Xdump::Decoder.new(catalog).decode("nat", dump)))
  end

  # The world tables with one sector per entry in `owners`, owned by that
  # country number (0 is unowned).
  def world(owners)
    sect = owners.each_with_index.map { |owner, i| { "xloc" => i * 2, "yloc" => 0, "owner" => owner } }
    { "sect" => sect, "nat" => decoded_nat, "ship" => [], "plane" => [], "land" => [], "nuke" => [] }
  end

  def stub_world(tables)
    allow(EmpireGateway).to receive(:open_session).and_return({ "id" => "deity-1" })
    allow(EmpireGateway).to receive(:close_session).and_return(true)
    allow(EmpireGateway).to receive(:capture_world).and_return(tables)
    allow(EmpireGateway).to receive(:run_command)
  end

  def stub_unreadable_world
    allow(EmpireGateway).to receive(:open_session).and_raise(EmpireGateway::Unavailable, "gateway down")
  end

  # R-31
  describe "#call with no ending_rule" do
    it "does nothing" do
      game.update!(ending_rule: nil)

      expect(GameEnder.new(game).call).to be(false)
      expect(game.reload).to be_running
    end
  end

  # R-31
  describe "#call with admin_declared rule" do
    it "does not evaluate automatically — admin_declared is manual only" do
      game.update!(ending_rule: "admin_declared")

      expect(GameEnder.new(game).call).to be(false)
      expect(game.reload).to be_running
    end
  end

  # R-31
  describe "#call with scheduled rule" do
    it "finishes the game when the scheduled end time has passed, recording standings ranked by sectors" do
      game.update!(ending_rule: "scheduled", ends_at: 1.hour.ago)
      stub_world(world([ 2, 1, 1, 0, 1 ]))

      expect(GameEnder.new(game).call).to be(true)

      expect(game.reload).to be_finished
      expect(game.ending_reason).to include("Scheduled end")
      expect(game.standings).to match([
        include("number" => 1, "name" => "Freedonia", "sectors" => 3),
        include("number" => 2, "name" => "Sylvania", "sectors" => 1)
      ])
      expect(game.standings.first.keys).to match_array(%w[
        number name sectors civilians military money tech research education happiness
        ships planes land_units nukes
      ])
    end

    it "does not finish before the scheduled end time" do
      game.update!(ending_rule: "scheduled", ends_at: 1.hour.from_now)
      stub_world(world([ 1, 2 ]))

      expect(GameEnder.new(game).call).to be(false)
      expect(game.reload).to be_running
      expect(EmpireGateway).not_to have_received(:capture_world)
    end

    it "records standings from the latest saved snapshot when the world can't be read" do
      game.update!(ending_rule: "scheduled", ends_at: 1.hour.ago)
      WorldSnapshot.capture!(game: game, turn: 6, tables: world([ 1, 1, 2 ]))
      WorldSnapshot.capture!(game: game, turn: 7, tables: world([ 1, 2, 2 ]))
      stub_unreadable_world

      expect(GameEnder.new(game).call).to be(true)
      expect(game.reload).to be_finished
      expect(game.standings.first).to include("number" => 2, "name" => "Sylvania", "sectors" => 2)
    end

    it "still finishes on time, without standings, when neither the world nor a snapshot can be read" do
      game.update!(ending_rule: "scheduled", ends_at: 1.hour.ago)
      stub_unreadable_world

      expect(GameEnder.new(game).call).to be(true)
      expect(game.reload).to be_finished
      expect(game.standings).to be_nil
    end
  end

  # R-31
  describe "#call with last_standing rule" do
    before do
      game.update!(ending_rule: "last_standing", turn: 5)
      FactoryBot.create(:country, game: game, number: 1)
      FactoryBot.create(:country, game: game, number: 2)
    end

    it "finishes the game when one country holds all remaining sectors" do
      stub_world(world([ 1, 1, 0, 1 ]))

      expect(GameEnder.new(game).call).to be(true)

      expect(game.reload).to be_finished
      expect(game.ending_reason).to include("Last country standing")
      expect(game.ending_reason).to eq("Last country standing: Freedonia is the only one holding sectors")
      expect(game.standings.first).to include("number" => 1, "name" => "Freedonia", "sectors" => 3)
    end

    it "does not finish when more than one country holds sectors" do
      stub_world(world([ 1, 2, 1 ]))

      expect(GameEnder.new(game).call).to be(false)
      expect(game.reload).to be_running
    end

    it "finishes when no countries hold any sectors" do
      stub_world(world([ 0, 0 ]))

      expect(GameEnder.new(game).call).to be(true)
      expect(game.reload).to be_finished
      expect(game.ending_reason).to include("No countries hold")
    end

    it "does not finish on a read that lacks the sector or nation table" do
      stub_world(world([ 1, 2 ]).except("sect"))

      expect(GameEnder.new(game).call).to be(false)
      expect(game.reload).to be_running
      expect(game.ending_checked_turn).to be_nil
    end

    it "does not finish when the world can't be read" do
      stub_unreadable_world

      expect(GameEnder.new(game).call).to be(false)
      expect(game.reload).to be_running
    end

    it "closes the deity session it opened" do
      stub_world(world([ 1, 2 ]))

      GameEnder.new(game).call

      expect(EmpireGateway).to have_received(:close_session).with(game: "alpha", session_id: "deity-1")
    end
  end

  # R-72
  describe "#call with last_standing rule, called every minute" do
    before do
      game.update!(ending_rule: "last_standing", turn: 5)
      FactoryBot.create(:country, game: game, number: 1)
      FactoryBot.create(:country, game: game, number: 2)
    end

    it "reads the world once per turn" do
      stub_world(world([ 1, 2 ]))

      2.times { GameEnder.new(game.reload).call }

      expect(EmpireGateway).to have_received(:capture_world).once
      expect(game.reload.ending_checked_turn).to eq(5)
    end

    it "reads it again once the turn has advanced" do
      stub_world(world([ 1, 2 ]))
      GameEnder.new(game).call

      game.update!(turn: 6)
      GameEnder.new(game.reload).call

      expect(EmpireGateway).to have_received(:capture_world).twice
    end

    it "tries again in the same turn when the read failed" do
      stub_unreadable_world
      GameEnder.new(game).call
      expect(game.reload.ending_checked_turn).to be_nil

      stub_world(world([ 1, 2 ]))
      GameEnder.new(game.reload).call

      expect(EmpireGateway).to have_received(:capture_world).once
      expect(game.reload.ending_checked_turn).to eq(5)
    end

    it "waits for the turn to be known" do
      game.update!(turn: nil)
      stub_world(world([ 1 ]))

      expect(GameEnder.new(game).call).to be(false)
      expect(EmpireGateway).not_to have_received(:capture_world)
    end
  end

  # R-31
  describe "#call with last_standing rule on a one-country game" do
    it "does not fire, and doesn't read the world" do
      game.update!(ending_rule: "last_standing")
      FactoryBot.create(:country, game: game, number: 1)
      stub_world(world([ 1 ]))

      expect(GameEnder.new(game).call).to be(false)
      expect(game.reload).to be_running
      expect(EmpireGateway).not_to have_received(:capture_world)
    end
  end

  # R-163
  describe "#call on an idle game" do
    include ActiveSupport::Testing::TimeHelpers

    let(:creator) { FactoryBot.create(:user) }
    let(:start) { Time.utc(2026, 11, 1, 12) }
    let(:game) { FactoryBot.create(:game, name: "alpha", status: "running", set_up_at: start, created_by: creator) }

    before { stub_unreadable_world }

    def call_at(time) = travel_to(time) { GameEnder.new(game.reload).call }

    def command_at(time)
      country = game.countries.first || FactoryBot.create(:country, game: game)
      Command.create!(game: game, country: country, sequence: country.id + time.to_i, issued_at: time,
                      command: "map", output: Command.gzip("[]"))
    end

    it "warns the creator once at 7 days, then ends the game at 10" do
      expect(call_at(start + 7.days - 1.minute)).to be(false)
      expect(game.reload.idle_warned_at).to be_nil

      expect { 2.times { |n| call_at(start + 7.days + n.minutes) } }.to have_enqueued_mail(GameMailer, :idle_warning).once

      expect(call_at(start + 10.days - 1.minute)).to be(false)
      expect { expect(call_at(start + 10.days)).to be(true) }.to have_enqueued_mail(GameMailer, :idled_out).once
      expect(game.reload).to be_finished
      expect(game.ending_reason).to eq("Nobody gave a command for 10 days.")
      expect(game.finished_by).to be_nil
    end

    it "starts over when anyone gives a command, with a new warning" do
      call_at(start + 7.days)
      command_at(start + 9.days)

      expect(call_at(start + 10.days)).to be(false)
      expect { call_at(start + 16.days) }.to have_enqueued_mail(GameMailer, :idle_warning).once
      expect(call_at(start + 19.days)).to be(true)
    end

    it "gives a game found idle long past 10 days its full notice first" do
      expect(call_at(start + 30.days)).to be(false)
      expect(call_at(start + 33.days - 1.minute)).to be(false)
      expect(call_at(start + 33.days)).to be(true)
    end

    it "ends a game that has another ending rule, or no creator to mail" do
      game.update!(ending_rule: "admin_declared", created_by: nil)

      expect { call_at(start + 7.days) }.not_to have_enqueued_mail(GameMailer, :idle_warning)
      expect { expect(call_at(start + 10.days)).to be(true) }.not_to have_enqueued_mail(GameMailer, :idled_out)
    end

    it "sends a creator who holds a country only the mail every player gets" do
      FactoryBot.create(:country, game: game, user: creator)
      call_at(start + 7.days)

      ending = -> { call_at(start + 10.days) }
      expect { expect(&ending).to have_enqueued_mail(GameMailer, :game_finished).once }
        .not_to have_enqueued_mail(GameMailer, :idled_out)
    end

    it "doesn't warn about a game its schedule ends first" do
      game.update!(ending_rule: "scheduled", ends_at: start + 9.days)

      expect { call_at(start + 7.days) }.not_to have_enqueued_mail(GameMailer, :idle_warning)
      expect(call_at(start + 9.days)).to be(true)
      expect(game.reload.ending_reason).to include("Scheduled end")
    end
  end

  # R-31
  describe "a game that is not running" do
    it "does nothing for a pending game" do
      game.update!(status: "pending", ending_rule: "scheduled")

      expect(GameEnder.new(game).call).to be(false)
    end

    it "does nothing for an already-finished game" do
      game.update!(status: "finished", ending_rule: "scheduled", finished_at: Time.current)

      expect(GameEnder.new(game).call).to be(false)
    end
  end

  # R-77
  describe "#declare" do
    let(:admin) { FactoryBot.create(:user, :admin) }

    before { game.update!(ending_rule: "admin_declared") }

    it "finishes the game with the admin's reason, the standings and the admin" do
      FactoryBot.create(:country, game: game, number: 1)
      stub_world(world([ 1, 1, 2 ]))

      expect(GameEnder.new(game).declare(reason: "Everyone agreed", by: admin)).to be(true)

      game.reload
      expect(game).to be_finished
      expect(game.ending_reason).to eq("Everyone agreed")
      expect(game.finished_by).to eq(admin)
      expect(game.standings.first).to include("number" => 1, "sectors" => 2)
    end

    it "records standings from the latest saved snapshot when the world can't be read" do
      WorldSnapshot.capture!(game: game, turn: 3, tables: world([ 2, 2, 1 ]))
      stub_unreadable_world

      GameEnder.new(game).declare(reason: "Server is gone", by: admin)

      expect(game.reload).to be_finished
      expect(game.standings.first).to include("number" => 2, "sectors" => 2)
    end

    it "still finishes, without standings, when neither the world nor a snapshot can be read" do
      stub_unreadable_world

      GameEnder.new(game).declare(reason: "Server is gone", by: admin)

      expect(game.reload).to be_finished
      expect(game.standings).to be_nil
    end

    it "refuses a game that is neither pending nor running" do
      game.update!(status: "stopped", status_before_stop: "running")

      expect { GameEnder.new(game).declare(reason: "x", by: admin) }
        .to raise_error(ArgumentError, /not pending or running/)
    end

    it "finishes a pending game with no standings, without reading the world" do
      game.update!(status: "pending")
      allow(EmpireGateway).to receive(:capture_world)

      GameEnder.new(game).declare(reason: "Called off", by: admin)

      game.reload
      expect(game).to be_finished
      expect(game.standings).to be_nil
      expect(game.finished_by).to eq(admin)
      expect(EmpireGateway).not_to have_received(:capture_world)
    end
  end

  # R-78
  it "reads Empire only through the decoded world read, so no password reaches the standings" do
    game.update!(ending_rule: "scheduled", ends_at: 1.hour.ago)
    stub_world(world([ 1, 2 ]))

    GameEnder.new(game).call

    expect(EmpireGateway).not_to have_received(:run_command)
    stored = game.reload.standings.to_json
    expect(stored).not_to include("passwd")
    expect(stored).not_to include("fake-pass-1")
    expect(stored).not_to include("fake-deity-pw")
  end
end
