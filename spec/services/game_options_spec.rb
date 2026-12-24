require "rails_helper"

# R-19
RSpec.describe GameOptions, type: :service do
  describe "validation" do
    it "accepts default options with only a name" do
      options = GameOptions.new(name: "alpha")

      expect(options.name).to eq("alpha")
      expect(options.world_x).to eq(72)
      expect(options.world_y).to eq(36)
      expect(options.etu_per_update).to eq(60)
      expect(options.max_btus).to eq(640)
      expect(options.blitz).to be(false)
      expect(options.uses_food).to be(false)
      expect(options.update_minutes).to eq(120)
      expect(options.num_countries).to eq(6)
      expect(options.sectors_per_country).to eq(34)
      expect(options.starts_at).to be_nil
      expect(options.ends_at).to be_nil
      expect(options.ending_rule).to eq("admin_declared")
    end

    it "defaults ending_rule to scheduled when ends_at is set" do
      options = GameOptions.new(name: "alpha", ends_at: 1.week.from_now)

      expect(options.ending_rule).to eq("scheduled")
    end

    it "allows overriding ending_rule" do
      options = GameOptions.new(name: "alpha", ends_at: 1.week.from_now, ending_rule: "last_standing")

      expect(options.ending_rule).to eq("last_standing")
    end

    it "rejects a nil name" do
      expect { GameOptions.new(name: nil) }.to raise_error(GameOptions::Invalid, /name/)
    end

    it "rejects an empty name" do
      expect { GameOptions.new(name: "") }.to raise_error(GameOptions::Invalid, /name/)
    end

    it "rejects a name with uppercase letters" do
      expect { GameOptions.new(name: "Alpha") }.to raise_error(GameOptions::Invalid, /name/)
    end

    it "rejects a name starting with a hyphen" do
      expect { GameOptions.new(name: "-alpha") }.to raise_error(GameOptions::Invalid, /name/)
    end

    it "rejects a name with special characters" do
      expect { GameOptions.new(name: "alpha!") }.to raise_error(GameOptions::Invalid, /name/)
    end

    it "rejects a non-positive world_x" do
      expect { GameOptions.new(name: "alpha", world_x: 0) }.to raise_error(GameOptions::Invalid, /world_x/)
    end

    it "rejects a negative world_y" do
      expect { GameOptions.new(name: "alpha", world_y: -1) }.to raise_error(GameOptions::Invalid, /world_y/)
    end

    it "rejects an odd width or height, which Empire can't use" do
      expect { GameOptions.new(name: "alpha", world_x: 65, world_y: 32) }
        .to raise_error(GameOptions::Invalid, "World width must be an even number (got 65)")
      expect { GameOptions.new(name: "alpha", world_x: 64, world_y: 33) }
        .to raise_error(GameOptions::Invalid, "World height must be an even number (got 33)")
    end

    it "rejects a float for etu_per_update" do
      expect { GameOptions.new(name: "alpha", etu_per_update: 60.5) }.to raise_error(GameOptions::Invalid, /etu_per_update/)
    end

    it "rejects a string for max_btus" do
      expect { GameOptions.new(name: "alpha", max_btus: "640") }.to raise_error(GameOptions::Invalid, /max_btus/)
    end

    it "rejects a non-positive update_minutes" do
      expect { GameOptions.new(name: "alpha", update_minutes: 0) }.to raise_error(GameOptions::Invalid, /update_minutes/)
    end

    it "rejects num_countries below 1" do
      expect { GameOptions.new(name: "alpha", num_countries: 0) }.to raise_error(GameOptions::Invalid, /num_countries/)
    end

    it "rejects num_countries above 99" do
      expect { GameOptions.new(name: "alpha", num_countries: 100) }.to raise_error(GameOptions::Invalid, /num_countries/)
    end

    it "rejects a non-boolean blitz" do
      expect { GameOptions.new(name: "alpha", blitz: "true") }.to raise_error(GameOptions::Invalid, /blitz/)
    end

    it "rejects a non-boolean uses_food" do
      expect { GameOptions.new(name: "alpha", uses_food: "1") }.to raise_error(GameOptions::Invalid, /uses_food/)
    end

    it "rejects blitz as 1" do
      expect { GameOptions.new(name: "alpha", blitz: 1) }.to raise_error(GameOptions::Invalid, /blitz/)
    end

    it "rejects a string for starts_at" do
      expect { GameOptions.new(name: "alpha", starts_at: "2026-09-12T20:00:00Z") }.to raise_error(GameOptions::Invalid, /starts_at/)
    end

    it "accepts a Time for starts_at" do
      time = Time.current + 1.hour
      options = GameOptions.new(name: "alpha", starts_at: time)

      expect(options.starts_at).to eq(time)
    end

    it "rejects ends_at before starts_at" do
      starts_at = 1.week.from_now
      ends_at = starts_at - 1.hour

      expect { GameOptions.new(name: "alpha", starts_at: starts_at, ends_at: ends_at) }
        .to raise_error(GameOptions::Invalid, /ends_at must be after starts_at/)
    end

    it "rejects an invalid ending_rule" do
      expect { GameOptions.new(name: "alpha", ending_rule: "bogus") }.to raise_error(GameOptions::Invalid, /ending_rule/)
    end

    it "collects multiple errors" do
      expect { GameOptions.new(name: "Alpha", world_x: 0, blitz: "yes") }
        .to raise_error(GameOptions::Invalid, /name.*world_x.*blitz/)
    end
  end

  describe "#fairland_args" do
    it "is one continent per country, the islands, how jagged coasts are and the mountains, as strings" do
      expect(GameOptions.new(name: "alpha", num_countries: 6).fairland_args).to eq(%w[6 30 12 2 10 10])
    end
  end

  describe "#container_env" do
    it "returns all EMPIRE_* keys as strings" do
      options = GameOptions.new(name: "alpha")
      env = options.container_env

      expect(env).to eq({
        "EMPIRE_WORLD_X" => "72",
        "EMPIRE_WORLD_Y" => "36",
        "EMPIRE_ETU_PER_UPDATE" => "60",
        "EMPIRE_MAX_BTUS" => "640",
        "EMPIRE_BLITZ" => "0",
        "EMPIRE_NOFOOD" => "1",
        "EMPIRE_UPDATE_MINUTES" => "120",
        "EMPIRE_PRIVNAME" => "playempire",
        "EMPIRE_PRIVLOG" => "deity@mail.playempire.net",
        "EMPIRE_BACKUP_KEEP" => "288"
      })
    end

    it "renders blitz as 1 when blitz is true" do
      options = GameOptions.new(name: "alpha", blitz: true)

      expect(options.container_env["EMPIRE_BLITZ"]).to eq("1")
    end
  end

  describe "#econfig_content" do
    it "names the ship types file, which GameProvisioner writes beside it" do
      expect(GameOptions.new(name: "alpha").econfig_content).to match(/^custom_tables "ship_types"$/)
    end

    it "substitutes the options into the econfig template" do
      options = GameOptions.new(name: "alpha")
      content = options.econfig_content

      expect(content).to include('privname "playempire"')
      expect(content).to include('privlog  "deity@mail.playempire.net"')
      expect(content).to include("WORLD_X 72")
      expect(content).to include("WORLD_Y 36")
      expect(content).to include("etu_per_update 60")
      expect(content).to include("max_btus 640")
      expect(content).to include("BLITZ 0")
      # Empire's own default is NOFOOD on, so it is always written out.
      expect(content).to include("NOFOOD 1")
    end

    it "turns NOFOOD off for a game that uses food" do
      options = GameOptions.new(name: "alpha", uses_food: true)

      expect(options.container_env["EMPIRE_NOFOOD"]).to eq("0")
      expect(options.econfig_content).to include("NOFOOD 0")
    end

    it "substitutes blitz as 1 for a blitz game" do
      options = GameOptions.new(name: "alpha", blitz: true)

      expect(options.econfig_content).to include("BLITZ 1")
    end

    it "does not contain raw ERB tags" do
      options = GameOptions.new(name: "alpha")

      expect(options.econfig_content).not_to include("<%=")
      expect(options.econfig_content).not_to include("ENV.fetch")
    end

    it "reflects custom world dimensions" do
      options = GameOptions.new(name: "alpha", world_x: 128, world_y: 64)

      content = options.econfig_content
      expect(content).to include("WORLD_X 128")
      expect(content).to include("WORLD_Y 64")
    end
  end

  # GameOptions#econfig_content fills the template from container_env, so a
  # variable container_env lacks comes out blank.
  describe "the Empire config templates' variables" do
    let(:template_variables) do
      Dir[Rails.root.join("config/empire/*.erb")].flat_map do |path|
        File.read(path).scan(/ENV\.fetch\("(\w+)"\)/).flatten
      end.uniq
    end

    it "are all in container_env" do
      expect(template_variables).not_to be_empty
      expect(GameOptions.new(name: "alpha").container_env.keys).to include(*template_variables)
    end
  end

  describe "#game_attributes" do
    it "returns attributes for Game.create!" do
      options = GameOptions.new(name: "alpha")
      attrs = options.game_attributes

      expect(attrs).to include(
        name: "alpha",
        world_x: 72,
        world_y: 36,
        etu_per_update: 60,
        max_btus: 640,
        update_minutes: 120,
        blitz: false,
        settings: { "uses_food" => false, "sectors_per_country" => 34, "mountain_percent" => 10, "coast_percent" => 10,
                    "islands_per_country" => 2, "island_size" => 2 },
        status: "pending",
        ending_rule: "admin_declared"
      )
    end

    it "carries the same update interval the schedule is rendered with" do
      options = GameOptions.new(name: "alpha", update_minutes: 15)

      expect(options.game_attributes[:update_minutes]).to eq(15)
      expect(ScheduleRenderer.new(options).render).to eq("every 15 minutes")
    end

    it "omits starts_at and ends_at when not set" do
      options = GameOptions.new(name: "alpha")

      expect(options.game_attributes).not_to have_key(:starts_at)
      expect(options.game_attributes).not_to have_key(:ends_at)
    end

    it "includes starts_at when set" do
      time = 1.hour.from_now
      options = GameOptions.new(name: "alpha", starts_at: time)

      expect(options.game_attributes[:starts_at]).to eq(time)
    end

    it "includes ends_at when set" do
      time = 1.week.from_now
      options = GameOptions.new(name: "alpha", ends_at: time)

      expect(options.game_attributes[:ends_at]).to eq(time)
    end

    it "defaults ending_rule to scheduled when ends_at is set" do
      options = GameOptions.new(name: "alpha", ends_at: 1.week.from_now)

      expect(options.game_attributes[:ending_rule]).to eq("scheduled")
    end
  end

  describe "agreement between renderings" do
    it "game_attributes and econfig_content agree on world_x" do
      options = GameOptions.new(name: "alpha", world_x: 100)

      expect(options.game_attributes[:world_x].to_s)
        .to eq(options.container_env["EMPIRE_WORLD_X"])
      expect(options.econfig_content)
        .to include("WORLD_X #{options.game_attributes[:world_x]}")
    end

    it "game_attributes and econfig_content agree on world_y" do
      options = GameOptions.new(name: "alpha", world_y: 48)

      expect(options.game_attributes[:world_y].to_s)
        .to eq(options.container_env["EMPIRE_WORLD_Y"])
      expect(options.econfig_content)
        .to include("WORLD_Y #{options.game_attributes[:world_y]}")
    end

    it "game_attributes and econfig_content agree on etu_per_update" do
      options = GameOptions.new(name: "alpha", etu_per_update: 120)

      expect(options.game_attributes[:etu_per_update].to_s)
        .to eq(options.container_env["EMPIRE_ETU_PER_UPDATE"])
      expect(options.econfig_content)
        .to include("etu_per_update #{options.game_attributes[:etu_per_update]}")
    end

    it "game_attributes and econfig_content agree on max_btus" do
      options = GameOptions.new(name: "alpha", max_btus: 1200)

      expect(options.game_attributes[:max_btus].to_s)
        .to eq(options.container_env["EMPIRE_MAX_BTUS"])
      expect(options.econfig_content)
        .to include("max_btus #{options.game_attributes[:max_btus]}")
    end

    it "game_attributes and econfig_content agree on blitz" do
      options = GameOptions.new(name: "alpha", blitz: true)

      blitz_value = options.game_attributes[:blitz] ? "1" : "0"
      expect(blitz_value).to eq(options.container_env["EMPIRE_BLITZ"])
      expect(options.econfig_content).to include("BLITZ #{blitz_value}")
    end

    it "game_attributes and econfig_content agree on uses_food" do
      [ true, false ].each do |uses_food|
        options = GameOptions.new(name: "alpha", uses_food: uses_food)

        expect(options.game_attributes[:settings]).to include("uses_food" => uses_food)
        expect(options.econfig_content).to include("NOFOOD #{uses_food ? 0 : 1}")
        expect(GameOptions.restore(**options.to_h).uses_food).to be(uses_food)
      end
    end
  end
end

# R-152
RSpec.describe GameOptions, "sectors per country", type: :service do
  it "gives the home island every sector the small islands don't take" do
    expect(GameOptions.new(name: "alpha", num_countries: 5, sectors_per_country: 60).fairland_args).to eq(%w[5 56 10 2 10 10])
  end

  it "refuses fewer sectors than the smallest home island and the small islands need" do
    expect(GameOptions.new(name: "alpha", sectors_per_country: 10).country_land.home_island).to eq(GameOptions::MIN_HOME_ISLAND)
    expect { GameOptions.new(name: "alpha", sectors_per_country: 9) }
      .to raise_error(GameOptions::Invalid, /sectors_per_country must be at least 10, 4 for the small islands and 6 for a home island/)
    expect(GameOptions.new(name: "alpha", sectors_per_country: 6, islands_per_country: 0).fairland_args[1]).to eq("6")
    expect { GameOptions.new(name: "alpha", sectors_per_country: 65, islands_per_country: 6, island_size: 10) }
      .to raise_error(GameOptions::Invalid, /must be at least 66/)
  end
end

# R-178
RSpec.describe GameOptions, "the shape of the land", type: :service do
  let(:shape) { { mountain_percent: 25, coast_percent: 40, islands_per_country: 3, island_size: 5 } }

  it "reaches fairland's arguments and the game's settings, and survives the trip through the provisioning job" do
    options = GameOptions.new(name: "alpha", num_countries: 4, sectors_per_country: 60, **shape)

    expect(options.fairland_args).to eq(%w[4 45 12 5 40 25])
    expect(options.game_attributes[:settings]).to include(shape.stringify_keys)
    expect(GameOptions.restore(**options.to_h).fairland_args).to eq(options.fairland_args)
  end

  it "can be no mountains, round coasts and no small islands" do
    options = GameOptions.new(name: "alpha", mountain_percent: 0, coast_percent: 0, islands_per_country: 0)

    expect(options.fairland_args).to eq(%w[6 34 0 2 0 0])
  end

  it "refuses numbers fairland wouldn't take, naming each" do
    expect { GameOptions.new(name: "alpha", mountain_percent: 101, coast_percent: -1, islands_per_country: nil, island_size: 0) }
      .to raise_error(GameOptions::Invalid, /mountain_percent must be 0..100.*coast_percent.*islands_per_country.*island_size must be 1..99/)
  end
end

# R-166
RSpec.describe GameOptions, "hours of play", type: :service do
  let(:hours) { { opens_utc_hour: 13, closes_utc_hour: 3 } }

  it "go into the game's settings, and are left out for a game open around the clock" do
    expect(GameOptions.new(name: "alpha", **hours).game_attributes[:settings])
      .to include("opens_utc_hour" => 13, "closes_utc_hour" => 3)
    expect(GameOptions.new(name: "alpha", opens_utc_hour: 5, closes_utc_hour: 5).game_attributes[:settings].keys)
      .not_to include("opens_utc_hour", "closes_utc_hour")
  end

  it "survive the trip through the provisioning job's options" do
    options = GameOptions.new(name: "alpha", **hours)

    expect(ScheduleRenderer.new(GameOptions.restore(**options.to_h), anchor: Time.utc(2027, 1, 5)).render)
      .to eq(ScheduleRenderer.new(options, anchor: Time.utc(2027, 1, 5)).render)
  end

  it "must be whole hours of the day" do
    expect { GameOptions.new(name: "alpha", opens_utc_hour: 24, closes_utc_hour: -1) }
      .to raise_error(GameOptions::Invalid, /opens_utc_hour must be 0..23.*closes_utc_hour must be 0..23/)
  end

  it "must be at least as long as the update interval" do
    expect(GameOptions.new(name: "alpha", update_minutes: 840, **hours).update_minutes).to eq(840)
    expect { GameOptions.new(name: "alpha", update_minutes: 841, **hours) }
      .to raise_error(GameOptions::Invalid, /at most 840, the minutes the game is open each day/)
  end

  it "must cover the start time" do
    tomorrow = 1.day.from_now.utc.beginning_of_day
    expect(GameOptions.new(name: "alpha", starts_at: tomorrow + 13.hours, **hours).starts_at).to eq(tomorrow + 13.hours)
    expect { GameOptions.new(name: "alpha", starts_at: tomorrow + 3.hours, **hours) }
      .to raise_error(GameOptions::Invalid, /start time must be during the hours of play/)
  end
end
