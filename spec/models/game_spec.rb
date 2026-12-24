require "rails_helper"

RSpec.describe Game, type: :model do
  describe "the name" do
    it "has to be unique" do
      FactoryBot.create(:game, name: "alpha")

      expect(FactoryBot.build(:game, name: "alpha")).not_to be_valid
    end

    # It reaches the gateway as a URL path segment and names an Empire
    # container, so anything needing escaping is a problem somewhere.
    it "refuses characters that would need escaping in a path" do
      expect(FactoryBot.build(:game, name: "alpha/beta")).not_to be_valid
      expect(FactoryBot.build(:game, name: "Alpha")).not_to be_valid
      expect(FactoryBot.build(:game, name: "-alpha")).not_to be_valid
      expect(FactoryBot.build(:game, name: "alpha-2")).to be_valid
    end

    it "is what the game is known by in a URL" do
      expect(FactoryBot.build(:game, name: "alpha").to_param).to eq("alpha")
    end
  end

  describe "defaults" do
    it "creates an ordinary game rather than a blitz, unlike Empire's own default" do
      expect(FactoryBot.create(:game).blitz).to be(false)
    end
  end

  # R-19
  describe "settings" do
    it "doesn't use food when the game never set uses_food, as Empire's own default has it" do
      expect(FactoryBot.create(:game).uses_food?).to be(false)
    end

    it "uses food when the setting says so, however its key was written" do
      expect(FactoryBot.create(:game, settings: { "uses_food" => true }).uses_food?).to be(true)
      expect(FactoryBot.create(:game, settings: { uses_food: true }).reload.uses_food?).to be(true)
      expect(FactoryBot.build(:game, settings: { uses_food: true }).uses_food?).to be(true)
    end

    it "keeps settings it has no reader for" do
      game = FactoryBot.create(:game, settings: { "uses_food" => true, "something_new" => 3 })

      expect(game.reload.settings).to eq({ "uses_food" => true, "something_new" => 3 })
    end

    it "gives 34 sectors per country for a game created before it was a choice" do
      expect(FactoryBot.create(:game).sectors_per_country).to eq(34)
      expect(FactoryBot.create(:game, settings: { "sectors_per_country" => 60 }).sectors_per_country).to eq(60)
    end

    it "refuses settings that aren't an object, or a value its reader couldn't use" do
      expect(FactoryBot.build(:game, settings: [])).not_to be_valid
      expect(FactoryBot.build(:game, settings: { "uses_food" => "yes" })).not_to be_valid
      expect(FactoryBot.build(:game, settings: { "sectors_per_country" => "34" })).not_to be_valid
      expect(FactoryBot.build(:game, settings: { "sectors_per_country" => 0 })).not_to be_valid
      expect(FactoryBot.build(:game, settings: { "mountain_percent" => "10" })).not_to be_valid
      expect(FactoryBot.build(:game, settings: { "coast_percent" => -1 })).not_to be_valid
      expect(FactoryBot.build(:game, settings: { "island_size" => 0 })).not_to be_valid
    end
  end

  describe "#country_for" do
    it "finds the country a user holds in this game" do
      game = FactoryBot.create(:game)
      user = FactoryBot.create(:user)
      country = FactoryBot.create(:country, game: game, user: user)

      expect(game.country_for(user)).to eq(country)
    end

    it "is nil for a user with no country here" do
      game = FactoryBot.create(:game)

      expect(game.country_for(FactoryBot.create(:user))).to be_nil
    end
  end

  describe "connection details" do
    it "reports the host and port stored on the game" do
      game = FactoryBot.build(:game, empire_host: "playempire-empire-beta", empire_port: 6666)

      expect(game.empire_host_or_default).to eq("playempire-empire-beta")
      expect(game.empire_port_or_default).to eq(6666)
    end

    it "defaults to localhost and 6665 when the columns are nil" do
      game = FactoryBot.build(:game)

      expect(game.empire_host_or_default).to eq("127.0.0.1")
      expect(game.empire_port_or_default).to eq(6665)
    end

    it "has no host when the columns are nil and the environment sets no default" do
      original = Rails.application.config.x.empire_default_host
      Rails.application.config.x.empire_default_host = nil
      game = FactoryBot.build(:game)

      expect(game.empire_host_or_default).to be_nil
    ensure
      Rails.application.config.x.empire_default_host = original
    end

    it "refuses a port outside the valid range" do
      expect(FactoryBot.build(:game, empire_port: 0)).not_to be_valid
      expect(FactoryBot.build(:game, empire_port: 99999)).not_to be_valid
      expect(FactoryBot.build(:game, empire_port: nil)).to be_valid
    end
  end

  describe "ending rules" do
    it "accepts a valid ending rule" do
      expect(FactoryBot.build(:game, ending_rule: "scheduled")).to be_valid
      expect(FactoryBot.build(:game, ending_rule: "last_standing")).to be_valid
      expect(FactoryBot.build(:game, ending_rule: "admin_declared")).to be_valid
    end

    it "refuses an invalid ending rule" do
      expect(FactoryBot.build(:game, ending_rule: "coin_flip")).not_to be_valid
    end

    it "allows no ending rule" do
      expect(FactoryBot.build(:game, ending_rule: nil)).to be_valid
    end
  end

  describe "#finished?" do
    it "is true when the status is finished" do
      expect(FactoryBot.build(:game, status: "finished")).to be_finished
    end

    it "is false when the status is running" do
      expect(FactoryBot.build(:game, status: "running")).not_to be_finished
    end
  end

  # R-32
  describe "#finish!" do
    it "sets the status, finished_at, reason, and standings" do
      game = FactoryBot.create(:game, status: "running")
      standings = [ { number: 1, name: "Freedonia", status: "active" } ]

      game.finish!(reason: "Test ending", standings: standings)

      expect(game.reload).to be_finished
      expect(game.finished_at).to be_present
      expect(game.ending_reason).to eq("Test ending")
      expect(game.standings).to eq([ { "number" => 1, "name" => "Freedonia", "status" => "active" } ])
      expect(game.finished_by).to be_nil
    end

    it "records the admin who declared it finished" do
      game = FactoryBot.create(:game, status: "running")
      admin = FactoryBot.create(:user, :admin)

      game.finish!(reason: "Called it", by: admin)

      expect(game.reload.finished_by).to eq(admin)
    end

    it "refuses to finish a game that is already finished" do
      game = FactoryBot.create(:game, status: "finished", finished_at: Time.current)

      expect { game.finish!(reason: "again") }.to raise_error(ArgumentError)
    end

    it "queues stopping its container" do
      game = FactoryBot.create(:game, status: "running", container_name: "playempire-game-7")

      expect {
        game.finish!(reason: "Over")
      }.to have_enqueued_job(GameContainerStopJob).with(game)
    end

    it "queues one finished mail for each country a player claimed" do
      game = FactoryBot.create(:game, status: "running")
      FactoryBot.create(:country, game: game, number: 1)
      FactoryBot.create(:country, game: game, number: 2)
      FactoryBot.create(:country, game: game, number: 3, user: nil)

      expect {
        game.finish!(reason: "Over")
      }.to have_enqueued_mail(GameMailer, :game_finished).exactly(2).times
    end

    it "queues no mail when it refuses an already-finished game" do
      game = FactoryBot.create(:game, status: "finished", finished_at: Time.current)
      FactoryBot.create(:country, game: game, number: 1)

      expect {
        expect { game.finish!(reason: "again") }.to raise_error(ArgumentError)
      }.not_to have_enqueued_mail(GameMailer, :game_finished)
    end

    it "queues nothing for a game that never got a container" do
      game = FactoryBot.create(:game, status: "running", container_name: nil)

      expect {
        game.finish!(reason: "Over")
      }.not_to have_enqueued_job(GameContainerStopJob)
    end

    it "works without standings" do
      game = FactoryBot.create(:game, status: "running")

      game.finish!(reason: "No standings needed")

      expect(game.reload).to be_finished
      expect(game.standings).to be_nil
    end
  end

  # R-155
  describe "#finish! on a game that never started" do
    it "mails each player with an active reservation that it won't be played" do
      game = FactoryBot.create(:game, status: "pending", starts_at: 1.day.from_now)
      FactoryBot.create(:country, game: game, number: 1, user: nil)
      ada = FactoryBot.create(:game_reservation, game: game)
      bob = FactoryBot.create(:game_reservation, game: game)
      FactoryBot.create(:game_reservation, game: game).cancel!

      expect { game.finish!(reason: "Nobody came") }
        .to have_enqueued_mail(GameMailer, :game_called_off).exactly(2).times
        .and have_enqueued_mail(GameMailer, :game_called_off).with(params: { reservation: ada }, args: []).once
        .and have_enqueued_mail(GameMailer, :game_called_off).with(params: { reservation: bob }, args: []).once
    end

    it "sends none for a running game, whose reservations have become countries or been answered" do
      game = FactoryBot.create(:game, status: "running")
      FactoryBot.create(:game_reservation, game: game)

      expect { game.finish!(reason: "Over") }.not_to have_enqueued_mail(GameMailer, :game_called_off)
    end
  end

  describe "#status_in_words" do
    it "describes a pending game with a start time" do
      game = FactoryBot.build(:game, status: "pending", starts_at: 3.days.from_now)
      expect(game.status_in_words).to start_with("starts in")
    end

    it "describes a pending game without a start time" do
      game = FactoryBot.build(:game, status: "pending", starts_at: nil)
      expect(game.status_in_words).to eq("pending")
    end

    it "describes a running game with a turn number" do
      game = FactoryBot.build(:game, status: "running", turn: 41)
      expect(game.status_in_words).to eq("running, turn 41")
    end

    it "describes a running game without a turn number" do
      game = FactoryBot.build(:game, status: "running", turn: nil)
      expect(game.status_in_words).to eq("running")
    end

    it "describes a finished game in days" do
      game = FactoryBot.build(:game, status: "finished", finished_at: 2.days.ago)
      expect(game.status_in_words).to eq("finished 2 days ago")
    end

    it "describes a game finished hours ago in hours" do
      game = FactoryBot.build(:game, status: "finished", finished_at: 170.minutes.ago)
      expect(game.status_in_words).to eq("finished 2 hours ago")
    end

    it "describes a game finished minutes ago in minutes" do
      game = FactoryBot.build(:game, status: "finished", finished_at: 5.minutes.ago)
      expect(game.status_in_words).to eq("finished 5 minutes ago")
    end
  end

  describe "#world_shape" do
    it "includes dimensions and blitz flag for a blitz game" do
      game = FactoryBot.build(:game, world_x: 64, world_y: 32, blitz: true)
      expect(game.world_shape).to eq("64\u00d732 blitz")
    end

    it "includes only dimensions for a non-blitz game" do
      game = FactoryBot.build(:game, world_x: 64, world_y: 32, blitz: false)
      expect(game.world_shape).to eq("64\u00d732")
    end
  end

  # R-56
  describe "#destroy" do
    it "deletes everything recorded about the game, and keeps its reports without it" do
      game = FactoryBot.create(:game)
      sender = FactoryBot.create(:country, game: game)
      recipient = FactoryBot.create(:country, game: game)
      FactoryBot.create(:game_reservation, game: game)
      message = Message.create!(game: game, sender: sender, kind: :direct, body: "hi")
      message.deliveries.create!(recipient: recipient)
      SeriousMatch.create!(recordable: message, game: game, word: "word")
      Scrollback.create!(country: sender)
      Command.create!(game: game, country: sender, sequence: 1, issued_at: Time.current, command: "nation", output: "ok")
      WorldSnapshot.create!(game: game, turn: 1, captured_at: Time.current, kind: :full, data: WorldSnapshot.gzip("{}"))
      Slice.create!(game: game, centre_x: 1, centre_y: 1, turn_from: 1, turn_to: 1)
      report = Report.capture(recordable: message, reporter: FactoryBot.create(:user))

      game.destroy!

      expect(Game.exists?(game.id)).to be false
      [ Country, GameReservation, Message, MessageDelivery, SeriousMatch, Scrollback, Command, WorldSnapshot, Slice ]
        .each { |model| expect(model.count).to eq(0), "#{model.name} rows remain" }
      expect(report.reload).to have_attributes(game_id: nil, reportable_id: nil, body: "hi")
    end
  end

  describe "#waiting_reservations" do
    it "is the active reservations whose player holds no country in the game" do
      game = FactoryBot.create(:game)
      placed = FactoryBot.create(:user)
      waiting = FactoryBot.create(:game_reservation, game: game)
      FactoryBot.create(:game_reservation, game: game, user: placed)
      FactoryBot.create(:country, game: game, user: placed)
      FactoryBot.create(:game_reservation, game: game, cancelled_at: Time.current)

      expect(game.reload.waiting_reservations).to eq([ waiting ])
    end
  end

  describe "#update_frequency" do
    it "gives the real-time interval when the game knows it" do
      game = FactoryBot.build(:game, etu_per_update: 60, update_minutes: 15)
      expect(game.update_frequency).to eq("every 15 minutes")
    end

    it "gives minutes under an hour, and hours from there up" do
      frequencies = [ 1, 59, 60, 61, 90, 120, 150, 10_080 ].index_with do |minutes|
        FactoryBot.build(:game, update_minutes: minutes).update_frequency
      end

      expect(frequencies).to eq(
        1 => "every 1 minute", 59 => "every 59 minutes", 60 => "every hour",
        61 => "every 1 hour 1 minute", 90 => "every 1 hour 30 minutes", 120 => "every 2 hours",
        150 => "every 2 hours 30 minutes", 10_080 => "every 168 hours"
      )
    end

    it "falls back to the ETU rate when it doesn't" do
      game = FactoryBot.build(:game, etu_per_update: 60, update_minutes: nil)
      expect(game.update_frequency).to eq("every 60 ETUs")
    end
  end

  describe ".update_minutes_in_schedule" do
    it "reads the first repeating line, in minutes or hours" do
      expect(Game.update_minutes_in_schedule("every 10 minutes\n")).to eq(10)
      expect(Game.update_minutes_in_schedule("2030-01-05 20:00\nevery 2 hours until 2030-01-06 20:00\n")).to eq(120)
      expect(Game.update_minutes_in_schedule("every 5 minutes\nevery 30 minutes\n")).to eq(5)
    end

    it "is nil for a schedule with no repeating line" do
      expect(Game.update_minutes_in_schedule("2030-01-05 20:00\n")).to be_nil
      expect(Game.update_minutes_in_schedule("")).to be_nil
    end

    # R-166
    it "reads the gap between updates from the schedule of a game with hours of play" do
      schedule = lambda do |minutes|
        options = GameOptions.new(name: "alpha", opens_utc_hour: 13, closes_utc_hour: 3, update_minutes: minutes)
        ScheduleRenderer.new(options, anchor: Time.utc(2027, 1, 5, 20)).render
      end

      expect([ 10, 60, 90, 420 ].map { |minutes| Game.update_minutes_in_schedule(schedule.call(minutes)) })
        .to eq([ 10, 60, 90, 420 ])
      expect(Game.update_minutes_in_schedule(schedule.call(840))).to eq(1440)
    end
  end

  describe "update_minutes" do
    it "may be empty but not zero" do
      expect(FactoryBot.build(:game, update_minutes: nil)).to be_valid
      expect(FactoryBot.build(:game, update_minutes: 0)).not_to be_valid
    end
  end

  describe "#started_running_at" do
    it "is the set-up time for a game that ran immediately" do
      set_up = Time.utc(2026, 9, 20, 8, 0, 0)
      game = FactoryBot.build(:game, status: "running", set_up_at: set_up)
      expect(game.started_running_at).to eq(set_up)
    end

    it "is the scheduled start for a game that waited as pending" do
      set_up = Time.utc(2026, 9, 20, 8, 0, 0)
      starts = Time.utc(2026, 9, 21, 9, 0, 0)
      game = FactoryBot.build(:game, status: "running", set_up_at: set_up, starts_at: starts)
      expect(game.started_running_at).to eq(starts)
    end

    it "is nil before the world is built" do
      expect(FactoryBot.build(:game, set_up_at: nil).started_running_at).to be_nil
    end
  end

  # R-73
  describe "admin stop and start" do
    it "stops a running game and starts it running again" do
      game = FactoryBot.create(:game, status: "running", set_up_at: 1.day.ago)

      game.record_stop!
      expect(game.reload).to have_attributes(status: "stopped", status_before_stop: "running")

      game.record_start!
      expect(game.reload).to have_attributes(status: "running", status_before_stop: nil)
    end

    it "starts a stopped pending game pending again" do
      game = FactoryBot.create(:game, status: "pending", set_up_at: 1.day.ago, starts_at: 2.days.from_now)

      game.record_stop!
      expect { game.record_start! }.not_to have_enqueued_job(GameStartJob)
      expect(game.reload).to have_attributes(status: "pending", status_before_stop: nil)
    end

    it "gives a pending game whose start went by while stopped another GameStartJob" do
      game = FactoryBot.create(:game, status: "pending", set_up_at: 2.days.ago, starts_at: 1.day.from_now)
      game.record_stop!
      game.update!(starts_at: 1.hour.ago)

      expect { game.record_start! }.to have_enqueued_job(GameStartJob).with(game)
      expect(game.reload.status).to eq("pending")
    end

    it "leaves a finished game finished" do
      game = FactoryBot.create(:game, status: "finished", finished_at: 1.day.ago)

      game.record_stop!
      expect(game.reload.status).to eq("finished")
      game.record_start!
      expect(game.reload.status).to eq("finished")
    end
  end

  describe "#last_command_at" do
    it "is the most recent command's issued time" do
      game = FactoryBot.create(:game)
      country = FactoryBot.create(:country, game: game)
      Command.create!(game: game, country: country, sequence: 1,
                      issued_at: Time.utc(2026, 9, 20, 8, 0, 0),
                      command: "move c", kind: :command, output: Command.gzip("[]"))

      expect(game.last_command_at).to eq(Time.utc(2026, 9, 20, 8, 0, 0))
    end

    it "is nil when nobody has typed" do
      game = FactoryBot.create(:game)
      expect(game.last_command_at).to be_nil
    end
  end

  # R-145
  describe "name rules for a new game" do
    it "refuses a name longer than Game::NAME_LENGTH allows" do
      game = FactoryBot.build(:game, name: "a" * (Game::NAME_LENGTH.max + 1))

      expect(game).not_to be_valid
      expect(game.errors[:name]).to include(a_string_including("too long"))
    end

    it "refuses a name shorter than Game::NAME_LENGTH allows, such as the route name new" do
      game = FactoryBot.build(:game, name: "a" * (Game::NAME_LENGTH.min - 1))

      expect(game).not_to be_valid
      expect(game.errors[:name]).to include(a_string_including("too short"))
      expect(FactoryBot.build(:game, name: "new")).not_to be_valid
    end

    it "accepts names at both ends of Game::NAME_LENGTH" do
      expect(FactoryBot.build(:game, name: "a" * Game::NAME_LENGTH.min)).to be_valid
      expect(FactoryBot.build(:game, name: "a" * Game::NAME_LENGTH.max)).to be_valid
    end

    it "refuses a reserved name, also with hyphens or digits added" do
      %w[official admin sys-admin play-empire admin2 test-1].each do |name|
        game = FactoryBot.build(:game, name: name)

        expect(game).not_to be_valid, "expected #{name} to be refused"
        expect(game.errors[:name]).to include("is reserved. Choose a different one.")
      end
    end

    it "accepts a name that only contains a reserved word" do
      expect(FactoryBot.build(:game, name: "winter-empire")).to be_valid
      expect(FactoryBot.build(:game, name: "testbed")).to be_valid
    end

    it "refuses a name containing a word on a moderation list, even joined by hyphens" do
      Word.create!(kind: :serious, word: "bastard")
      game = FactoryBot.build(:game, name: "the-bastard-war")

      expect(game).not_to be_valid
      expect(game.errors[:name]).to include("is not allowed. Choose a different one.")
    end

    it "refuses a name with a part that begins with a listed word, whatever follows it" do
      Word.create!(kind: :serious, word: "bastard")
      Word.create!(kind: :replaceable, word: "darn")

      %w[bastard2 bastards the-bastard2-war darnation].each do |name|
        game = FactoryBot.build(:game, name: name)

        expect(game).not_to be_valid, "expected #{name} to be refused"
        expect(game.errors[:name]).to include("is not allowed. Choose a different one.")
      end
      expect(FactoryBot.build(:game, name: "goldarn")).to be_valid
    end

    it "still saves an existing game whose name was later added to a list" do
      game = FactoryBot.create(:game, name: "darn")
      Word.create!(kind: :replaceable, word: "darn")

      game.turn = 4
      expect(game.save).to be(true)
    end
  end

  describe ".pending_or_running" do
    it "returns exactly the pending and running games" do
      pending_game = FactoryBot.create(:game, status: "pending")
      running = FactoryBot.create(:game, status: "running")
      FactoryBot.create(:game, status: "stopped", status_before_stop: "running")
      FactoryBot.create(:game, status: "finished", finished_at: Time.current)

      expect(Game.pending_or_running).to contain_exactly(pending_game, running)
    end
  end
end
