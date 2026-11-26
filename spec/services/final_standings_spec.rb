require "rails_helper"

# R-31
RSpec.describe FinalStandings do
  def nat(cnum, name, stat: "active", money: 0, tech: 0.0, research: 0.0, education: 0.0, happiness: 0.0)
    { "cnum" => cnum, "cname" => name, "stat" => stat, "money" => money, "tech" => tech,
      "research" => research, "education" => education, "happiness" => happiness }
  end

  def sect(owner, civil: 0, milit: 0)
    @next_x = (@next_x || 0) + 2
    { "xloc" => @next_x, "yloc" => 0, "owner" => owner, "civil" => civil, "milit" => milit }
  end

  it "records every stat for each country in play" do
    tables = {
      "nat" => [
        nat(0, "POGO", stat: "deity"),
        nat(1, "Freedonia", money: 31_250, tech: 12.345, research: 3.5, education: 8.25, happiness: 4.0),
        nat(2, "Sylvania", money: 900, tech: 1.0)
      ],
      "sect" => [ sect(1, civil: 500, milit: 20), sect(1, civil: 250, milit: 5), sect(2, civil: 10), sect(0, civil: 99) ],
      "ship" => [ { "uid" => 1, "owner" => 1, "milit" => 7 }, { "uid" => 2, "owner" => 2, "milit" => 0 } ],
      "plane" => [ { "uid" => 1, "owner" => 1 }, { "uid" => 2, "owner" => 1 } ],
      "land" => [ { "uid" => 1, "owner" => 1, "milit" => 3 } ],
      "nuke" => [ { "uid" => 1, "owner" => 2 } ]
    }

    expect(FinalStandings.from_tables(tables)).to eq([
      { number: 1, name: "Freedonia", sectors: 2, civilians: 750, military: 35, money: 31_250,
        tech: 12.35, research: 3.5, education: 8.25, happiness: 4.0,
        ships: 1, planes: 2, land_units: 1, nukes: 0 },
      { number: 2, name: "Sylvania", sectors: 1, civilians: 10, military: 0, money: 900,
        tech: 1.0, research: 0.0, education: 0.0, happiness: 0.0,
        ships: 1, planes: 0, land_units: 0, nukes: 1 }
    ])
  end

  it "ranks by sectors, most first, and ties by country number" do
    tables = {
      "nat" => [ nat(3, "C"), nat(1, "A"), nat(2, "B") ],
      "sect" => [ sect(3), sect(3), sect(2), sect(1) ]
    }

    expect(FinalStandings.from_tables(tables).map { |entry| entry[:number] }).to eq([ 3, 1, 2 ])
  end

  it "leaves out the deity and unused slots, even when they own units" do
    tables = {
      "nat" => [ nat(0, "POGO", stat: "deity"), nat(4, "", stat: "unused"), nat(1, "Freedonia") ],
      "sect" => [ sect(1) ],
      "ship" => [ { "uid" => 1, "owner" => 0, "milit" => 0 } ]
    }

    expect(FinalStandings.from_tables(tables).map { |entry| entry[:number] }).to eq([ 1 ])
  end

  it "includes a country in play that holds no sectors" do
    tables = { "nat" => [ nat(1, "Freedonia"), nat(2, "Sylvania") ], "sect" => [ sect(1) ] }

    expect(FinalStandings.from_tables(tables).last).to include(number: 2, sectors: 0, civilians: 0)
  end

  it "counts a missing table as empty" do
    tables = { "nat" => [ nat(1, "Freedonia") ], "sect" => [ sect(1) ] }

    expect(FinalStandings.from_tables(tables).first).to include(ships: 0, planes: 0, land_units: 0, nukes: 0, military: 0)
  end
end
