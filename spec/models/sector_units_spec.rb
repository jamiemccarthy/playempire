require "rails_helper"

RSpec.describe SectorUnits do
  def ship(uid, type_name, x: 2, y: 0, name: "", fleet: "", **fields)
    { "uid" => uid, "type" => 0, "type_name" => type_name, "name" => name, "fleet" => fleet,
      "xloc" => x, "yloc" => y, "effic" => 100, "mobil" => 90, "tech" => 40, "off" => 0,
      "mission" => "none", "opx" => 0, "opy" => 0, "radius" => 0, "rflags" => [], "rpath" => "",
      "civil" => 0, "milit" => 0, "shell" => 0, "gun" => 0, "petrol" => 0, "iron" => 0, "dust" => 0,
      "bar" => 0, "food" => 0, "oil" => 0, "lcm" => 0, "hcm" => 0, "uw" => 0, "rad" => 0 }.merge(fields.transform_keys(&:to_s))
  end

  def plane(uid, type_name, x: 2, y: 0, wing: "", **fields)
    { "uid" => uid, "type" => 0, "type_name" => type_name, "wing" => wing, "xloc" => x, "yloc" => y,
      "effic" => 100, "mobil" => 30, "tech" => 40, "off" => 0, "mission" => "none", "opx" => 0, "opy" => 0,
      "radius" => 0, "range" => 8, "harden" => 0, "ship" => nil, "land" => nil, "flags" => [] }.merge(fields.transform_keys(&:to_s))
  end

  def land_unit(uid, type_name, x: 2, y: 0, army: "", **fields)
    { "uid" => uid, "type" => 0, "type_name" => type_name, "army" => army, "xloc" => x, "yloc" => y,
      "effic" => 100, "mobil" => 30, "tech" => 40, "off" => 0, "mission" => "none", "opx" => 0, "opy" => 0,
      "radius" => 0, "harden" => 0, "retreat" => 42, "rflags" => [], "rpath" => "", "ship" => nil, "land" => nil,
      "civil" => 0, "milit" => 0, "shell" => 0, "gun" => 0, "petrol" => 0, "iron" => 0, "dust" => 0,
      "bar" => 0, "food" => 0, "oil" => 0, "lcm" => 0, "hcm" => 0, "uw" => 0, "rad" => 0 }.merge(fields.transform_keys(&:to_s))
  end

  def nation(ships: [], planes: [], land: [], nukes: [])
    { "ships" => ships, "planes" => planes, "land" => land, "nukes" => nukes }
  end

  def sectors(**units) = described_class.new(nation(**units)).to_h

  # R-97
  describe "the hover lines" do
    it "lists fleets first, each with its ships, then the ships in no fleet on a line with no label" do
      result = sectors(ships: [
        ship(1, "dd   destroyer", fleet: "a"), ship(2, "dd   destroyer", fleet: "a"),
        ship(3, "cs   cargo ship", fleet: "a"),
        ship(4, "frg  frigate", fleet: "B", name: "Ariadne"), ship(5, "frg  frigate", fleet: "B"),
        ship(6, "frg  frigate", name: "Bob"), ship(7, "frg  frigate"), ship(8, "sb   submarine")
      ])

      expect(result.fetch("2,0").fetch("hover")).to eq([
        "fleet a: cargo ship, 2 destroyers",
        "fleet B: Ariadne, frigate",
        "Bob, frigate, submarine"
      ])
    end

    it "orders named ships before types, each alphabetically, and treats fleet letters as distinct by case" do
      result = sectors(ships: [
        ship(1, "sb   submarine", fleet: "A"), ship(2, "frg  frigate", fleet: "a"),
        ship(3, "frg  frigate", name: "zephyr"), ship(4, "dd   destroyer", name: "Ariadne"), ship(5, "cs   cargo ship")
      ])

      expect(result.fetch("2,0").fetch("hover")).to eq([ "fleet a: frigate", "fleet A: submarine", "Ariadne, zephyr, cargo ship" ])
    end

    it "lists only the ships in each sector, so a fleet spread over two sectors appears in both" do
      result = sectors(ships: [ ship(1, "dd   destroyer", fleet: "a"), ship(2, "dd   destroyer", fleet: "a", x: 4) ])

      expect(result.fetch("2,0").fetch("hover")).to eq([ "fleet a: destroyer" ])
      expect(result.fetch("4,0").fetch("hover")).to eq([ "fleet a: destroyer" ])
    end

    it "counts ships of a type the country's tech can't see by their type number" do
      unknown = ship(1, nil, type: 9).merge("type_name" => nil)
      result = sectors(ships: [ unknown, unknown.merge("uid" => 2) ])

      expect(result.fetch("2,0").fetch("hover")).to eq([ "2 of unknown type 9" ])
    end
  end

  # R-95
  describe "the ships in the sector info pane" do
    it "groups ships as the hover does, each by number, type and name, in number order" do
      result = sectors(ships: [ ship(5, "frg  frigate"), ship(3, "dd   destroyer", fleet: "a", name: "Ariadne"),
                                ship(4, "frg  frigate") ])

      groups = result.fetch("2,0").fetch("groups")
      expect(groups.map { |group| group.fetch("title") }).to eq([ "Fleet a", "No fleet" ])
      expect(groups.map { |group| group.fetch("units").map { |s| s.fetch("title") } })
        .to eq([ [ "#3 destroyer \"Ariadne\"" ], [ "#4 frigate", "#5 frigate" ] ])
    end

    it "gives efficiency, mobility and tech, then only the cargo the ship carries" do
      result = sectors(ships: [ ship(1, "cs   cargo ship", effic: 80, mobil: 12, tech: 55, food: 30, milit: 4, lcm: 9) ])

      stats = result.fetch("2,0").fetch("groups").first.fetch("units").first.fetch("stats")
      expect(stats).to eq([
        [ "Eff", "80%", "Efficiency" ], [ "Mob", "12", "Mobility" ], [ "Tech", "55", "Tech level" ],
        [ "Mil", "4", "Military" ], [ "Food", "30", "Food" ], [ "Lcm", "9", "Light construction materials" ]
      ])
    end

    it "notes the planes and land units aboard, whether it is stopped, its mission and its retreat orders" do
      carrier = ship(7, "cv   aircraft carrier", off: 1, mission: "interdiction", opx: 4, opy: -2, radius: 3,
                                                 rpath: "yu", rflags: %w[group injured torpedoed])
      result = sectors(
        ships: [ carrier ],
        planes: [ { "uid" => 11, "type_name" => "f1   Sopwith Camel", "ship" => 7, "xloc" => 2, "yloc" => 0 },
                  { "uid" => 12, "type_name" => "f1   Sopwith Camel", "ship" => -1, "xloc" => 2, "yloc" => 0 } ],
        land: [ { "uid" => 20, "type_name" => "inf  infantry", "ship" => 7, "xloc" => 2, "yloc" => 0 } ]
      )

      notes = result.fetch("2,0").fetch("groups").first.fetch("units").first.fetch("notes")
      expect(notes).to eq([
        "Planes aboard: #11 Sopwith Camel",
        "Land units aboard: #20 infantry",
        SectorUnits::STOPPED_NOTE,
        "Mission: interdiction at 4,-2, radius 3",
        "Retreat: path yu, when injured or torpedoed, with its fleet"
      ])
    end

    it "gives the ship's own speed, range and guns, and cargo against what its type can carry" do
      capacity = SectorUnits::CARGO.to_h { |column, _, _| [ column, 0 ] }.merge("milit" => 60, "food" => 60, "gun" => 2)
      type = { "nplanes" => 0, "nchoppers" => 0, "nxlight" => 0, "nland" => 0, "capacity" => capacity }
      figures = { "speed" => 42, "firing_range" => 4, "guns" => 2 }
      result = sectors(ships: [ ship(1, "dd   destroyer", tech: 200, food: 12, iron: 3, type_stats: type,
                                        figures: figures) ])

      stats = result.fetch("2,0").fetch("groups").first.fetch("units").first.fetch("stats")
      expect(stats.map { |label, value, _| [ label, value ] }).to eq([
        [ "Eff", "100%" ], [ "Mob", "90" ], [ "Tech", "200" ], [ "Spd", "42" ], [ "Rng", "4" ], [ "Fir", "2" ],
        [ "Mil", "0/60" ], [ "Gun", "0/2" ], [ "Iron", "3" ], [ "Food", "12/60" ]
      ])
    end

    it "leaves out a firing range and gun limit of 0" do
      type = { "nplanes" => 0, "nchoppers" => 0, "nxlight" => 0, "nland" => 0, "capacity" => {} }
      figures = { "speed" => 15, "firing_range" => 0, "guns" => 0 }
      result = sectors(ships: [ ship(1, "fb   fishing boat", type_stats: type, figures: figures) ])

      stats = result.fetch("2,0").fetch("groups").first.fetch("units").first.fetch("stats")
      expect(stats.map(&:first)).to eq(%w[Eff Mob Tech Spd])
    end

    it "says how many planes and land units the type holds, even with none aboard" do
      type = { "nplanes" => 4, "nchoppers" => 1, "nxlight" => 0, "nland" => 2, "capacity" => {} }
      result = sectors(
        ships: [ ship(7, "cv   aircraft carrier", type_stats: type) ],
        planes: [ { "uid" => 11, "type_name" => "f1   Sopwith Camel", "ship" => 7, "xloc" => 2, "yloc" => 0 } ]
      )

      notes = result.fetch("2,0").fetch("groups").first.fetch("units").first.fetch("notes")
      expect(notes).to eq([ "Planes aboard: #11 Sopwith Camel (holds 4 planes, 1 helicopter)",
                            "Land units aboard: none (holds 2 land units)" ])
    end

    it "leaves out what a ship doesn't have" do
      result = sectors(ships: [ ship(1, "fb   fishing boat") ])

      expect(result.fetch("2,0").fetch("groups").first.fetch("units").first.fetch("notes")).to eq([])
    end
  end

  # R-97
  describe "planes and land units in the hover" do
    it "lists them after the ships, by wing and army, each kind's units in no group on a line of its own" do
      result = sectors(
        ships: [ ship(1, "dd   destroyer") ],
        planes: [ plane(2, "f1   Sopwith Camel", wing: "a"), plane(3, "f1   Sopwith Camel", wing: "a"), plane(4, "re   recon") ],
        land: [ land_unit(5, "inf  infantry", army: "b"), land_unit(6, "inf  infantry", army: "b"), land_unit(7, "art  artillery"),
                land_unit(8, "cav  cavalry"), land_unit(9, "cav  cavalry"), land_unit(10, "eng  engineer"), land_unit(11, "eng  engineer") ]
      )

      expect(result.fetch("2,0").fetch("hover")).to eq([
        "destroyer",
        "wing a: 2 Sopwith Camels", "recon",
        "army b: 2 infantry units", "artillery, 2 cavalry units, 2 engineers"
      ])
      expect(result.fetch("2,0").fetch("labels")).to eq(
        "ships" => [ "destroyer" ], "planes" => [ "wing a: 2 Sopwith Camels", "recon" ],
        "land" => [ "army b: 2 infantry units", "artillery, 2 cavalry units, 2 engineers" ]
      )
    end

    it "leaves out a plane or land unit aboard a ship or another land unit" do
      result = sectors(
        ships: [ ship(1, "car  aircraft carrier") ],
        planes: [ plane(2, "f1   Sopwith Camel", ship: 1), plane(3, "nc   AH-1 Cobra", land: 4) ],
        land: [ land_unit(4, "inf  infantry"), land_unit(5, "spy  infiltrator", land: 4), land_unit(6, "mar  marines", ship: 1) ]
      )

      expect(result.fetch("2,0").fetch("hover")).to eq([ "aircraft carrier", "infantry" ])
    end
  end

  # R-95
  describe "planes and land units in the sector info pane" do
    it "groups them after the ships, by wing then No wing, and army then No army" do
      result = sectors(
        ships: [ ship(1, "dd   destroyer") ],
        planes: [ plane(3, "re   recon"), plane(2, "f1   Sopwith Camel", wing: "a") ],
        land: [ land_unit(5, "inf  infantry", army: "b"), land_unit(4, "art  artillery") ]
      )

      groups = result.fetch("2,0").fetch("groups")
      expect(groups.map { |group| [ group.fetch("title"), group.fetch("units").map { |unit| unit.fetch("title") } ] }).to eq([
        [ "No fleet", [ "#1 destroyer" ] ], [ "Wing a", [ "#2 Sopwith Camel" ] ], [ "No wing", [ "#3 recon" ] ],
        [ "Army b", [ "#5 infantry" ] ], [ "No army", [ "#4 artillery" ] ]
      ])
    end

    it "gives a plane its range, hardening, flags, any nuke it carries and its mission" do
      missile = plane(2, "icbm Minuteman", range: 30, harden: 60, flags: %w[airburst], mission: "air defense",
                                              opx: 1, opy: 1, radius: 4, off: 1)
      result = sectors(planes: [ missile ], nukes: [ { "uid" => 9, "type_name" => "10kt  fission", "plane" => 2 } ])

      unit = result.fetch("2,0").fetch("groups").sole.fetch("units").sole
      expect(unit.fetch("stats").map { |label, value, _| [ label, value ] }).to eq([
        [ "Eff", "100%" ], [ "Mob", "30" ], [ "Tech", "40" ], [ "Rng", "30" ], [ "Hard", "60" ]
      ])
      expect(unit.fetch("notes")).to eq([
        "Carrying nuke #9 10kt fission", "Nuke set to airburst", SectorUnits::STOPPED_NOTE,
        "Mission: air defense at 1,1, radius 4"
      ])
    end

    it "gives a land unit its fortification, the efficiency it retreats below, its cargo, what it carries and its orders" do
      result = sectors(
        planes: [ plane(3, "nc   AH-1 Cobra", land: 4) ],
        land: [ land_unit(4, "inf  infantry", harden: 10, retreat: 30, food: 20, milit: 5, rpath: "gg",
                                              rflags: %w[group injured]),
                land_unit(5, "spy  infiltrator", land: 4) ]
      )

      unit = result.fetch("2,0").fetch("groups").sole.fetch("units").sole
      expect(unit.fetch("stats").map { |label, value, _| [ label, value ] }).to eq([
        [ "Eff", "100%" ], [ "Mob", "30" ], [ "Tech", "40" ], [ "Fort", "10" ], [ "Ret", "30%" ],
        [ "Mil", "5" ], [ "Food", "20" ]
      ])
      expect(unit.fetch("notes")).to eq([
        "Planes aboard: #3 AH-1 Cobra", "Land units aboard: #5 infiltrator",
        "Retreat: path gg, when injured, with its army"
      ])
    end
  end

  it "has no entry for a sector with no units" do
    expect(sectors).to eq({})
  end
end
