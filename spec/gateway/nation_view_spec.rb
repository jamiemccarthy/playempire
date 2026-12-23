require_relative "../../gateway/lib/empire"
require_relative "support/fixture_xdump_runner"

RSpec.describe Empire::NationView do
  def xdump_fixture(name)
    File.read(File.expand_path("../fixtures/empire/xdump/#{name}", __dir__))
  end

  # What a live Session#run batch looks like once the gateway has decoded it
  # — see Empire::SectorMapView's spec for the same shape.
  def batch_for(raw_text)
    lines = raw_text.each_line(chomp: true).map { |line|
      { kind: :data, runs: Empire::Protocol.decode_text(line) }
    }
    { lines: lines, prompt: { type: :command, minutes: 30, btus: 500 }, discarded: nil }
  end

  # A plain constant here would be a bug: Ruby assigns `FOO = ...` inside a
  # `describe` block to the top-level `Object::FOO`, lexically, not to the
  # example group — so a same-named constant in another spec file would
  # silently win depending on load order. A method scopes it to this group.
  def routes
    FixtureXdumpRunner::ROUTES.merge(
      "xdump meta ship" => "meta_ship.txt",
      "xdump ship *" => "ship.txt",
      "xdump meta ship-chr" => "meta_ship_chr.txt",
      "xdump ship-chr *" => "ship_chr.txt",
      "xdump meta ship-chr-flags" => "meta_ship_chr_flags.txt",
      "xdump ship-chr-flags *" => "ship_chr_flags.txt",
      "xdump meta plane" => "meta_plane.txt",
      "xdump plane *" => "plane.txt",
      "xdump meta land" => "meta_land.txt",
      "xdump land *" => "land.txt",
      "xdump meta nuke" => "meta_nuke.txt",
      "xdump nuke *" => "nuke.txt",
      "xdump meta retreat-flags" => "meta_retreat_flags.txt",
      "xdump retreat-flags *" => "retreat_flags.txt"
    )
  end

  let(:session) { instance_double(Empire::Session) }
  let(:sstat) { "" }

  before do
    allow(session).to receive(:run) do |command|
      next batch_for(sstat) if command == "sstat *"

      file = routes.fetch(command) { raise "no fixture routed for #{command.inspect}" }
      batch_for(xdump_fixture(file))
    end
  end

  describe ".fetch" do
    it "gathers the country summary and every unit table, real fixtures for a fresh country" do
      nation = described_class.fetch(session)

      expect(nation[:country]).to include(money: 123_456_789, btu: 640)
      expect(nation[:ships]).to eq([])
      expect(nation[:planes]).to eq([])
      expect(nation[:land]).to eq([])
      expect(nation[:nukes]).to eq([])
    end

    # A fresh country owns nothing, so .fetch should not spend a round trip
    # asking for a chr table it has no use for.
    # R-18
    it "does not ask for a unit type's chr table when the country owns none of that kind" do
      described_class.fetch(session)

      expect(session).not_to have_received(:run).with("xdump ship-chr *")
    end

    # R-18
    it "resolves a unit's type to its chr name, the same join SectorMap does for a sector's des" do
      ship_dump = <<~SHIP
        XDUMP ship 1787568068
        1 1 16 8 0 100 50 0 0 16 8 -1 0 "-" 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1 "Nellie" 0 ""
        /1
      SHIP
      allow(session).to receive(:run).with("xdump ship *").and_return(batch_for(ship_dump))

      ships = described_class.fetch(session)[:ships]

      expect(ships.size).to eq(1)
      expect(ships.first).to include(uid: 1, owner: 1, xloc: 16, yloc: 8, type: 0,
                                     type_name: "fb   fishing boat", name: "Nellie")
    end

    # R-97
    it "gives each unit its type's flags, and a ship its type's firing range" do
      ship_dump = <<~SHIP
        XDUMP ship 1787568068
        1 1 16 8 6 100 50 0 0 16 8 -1 0 "-" 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1 "" 0 ""
        2 1 16 8 0 100 50 0 0 16 8 -1 0 "-" 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1 "" 0 ""
        /2
      SHIP
      allow(session).to receive(:run).with("xdump ship *").and_return(batch_for(ship_dump))

      frigate, fishing_boat = described_class.fetch(session)[:ships]

      expect(frigate).to include(type_name: "frg  frigate", type_flags: [ "semi-land" ], type_frnge: 1)
      expect(fishing_boat).to include(type_flags: [ "fish", "canal" ], type_frnge: 0)
    end

    # R-95
    it "gives a ship what its type can carry" do
      ship_dump = <<~SHIP
        XDUMP ship 1787568068
        1 1 16 8 6 100 50 0 0 16 8 -1 0 "-" 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1 "" 0 ""
        /1
      SHIP
      allow(session).to receive(:run).with("xdump ship *").and_return(batch_for(ship_dump))

      frigate = described_class.fetch(session)[:ships].first

      expect(frigate.fetch(:type_stats)).to eq(
        nplanes: 0, nchoppers: 0, nxlight: 1, nland: 2,
        capacity: { civil: 0, milit: 60, shell: 10, gun: 2, petrol: 0, iron: 0, dust: 0, bar: 0,
                    food: 60, oil: 0, lcm: 0, hcm: 0, uw: 0, rad: 0 }
      )
    end

    # R-95
    context "when sstat lists the ships" do
      # In the columns a real server printed (2026-12-23).
      let(:sstat) do
        <<~SSTAT
          shp#              ship-type    x,y    eff  tech def spd vis rng fir
             1 frg  frigate             16,8    100%   50  50  27  25   2   3
          1024 fb   fishing boat       -16,-8    20%    0  10  10  15   0   0
          2 ships
        SSTAT
      end

      it "gives each ship its own speed, firing range and guns, by its number" do
        ship_dump = <<~SHIP
          XDUMP ship 1787568068
          1 1 16 8 6 100 50 0 0 16 8 -1 0 "-" 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1 "" 0 ""
          1024 1 -16 -8 0 20 50 0 0 16 8 -1 0 "-" 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1 "" 0 ""
          7 1 16 8 0 20 50 0 0 16 8 -1 0 "-" 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1 "" 0 ""
          /3
        SHIP
        allow(session).to receive(:run).with("xdump ship *").and_return(batch_for(ship_dump))

        expect(described_class.fetch(session)[:ships].to_h { |ship| [ ship[:uid], ship[:figures] ] }).to eq(
          1 => { speed: 27, firing_range: 2, guns: 3 }, 1024 => { speed: 10, firing_range: 0, guns: 0 }, 7 => nil
        )
      end
    end

    # A country can own a unit whose type its tech can't see (captured, bought,
    # or built for it by the deity), and `ship-chr` then has no row for it.
    # R-18
    it "keeps a unit whose type is missing from the type table, with nothing known about the type" do
      ship_dump = <<~SHIP
        XDUMP ship 1787568068
        1 1 16 8 9 100 50 0 0 16 8 -1 0 "-" 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1 "Prize" 0 ""
        2 1 16 8 0 100 50 0 0 16 8 -1 0 "-" 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1 "" 0 ""
        /2
      SHIP
      allow(session).to receive(:run).with("xdump ship *").and_return(batch_for(ship_dump))

      prize, fishing_boat = described_class.fetch(session)[:ships]

      expect(prize).to include(uid: 1, type: 9, name: "Prize", type_name: nil, type_flags: nil, type_frnge: nil)
      expect(fishing_boat).to include(type_name: "fb   fishing boat")
    end
  end

  # R-17
  describe "a country that has not broken sanctuary" do
    it "raises SanctuaryBlocked before ever asking about units" do
      allow(session).to receive(:run).with("xdump country *")
        .and_return(batch_for("Access to table country denied\ncommand failed"))

      expect { described_class.fetch(session) }.to raise_error(Empire::SanctuaryBlocked)
      expect(session).not_to have_received(:run).with("xdump ship *")
    end
  end
end
