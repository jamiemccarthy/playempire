require_relative "../../gateway/lib/empire"

RSpec.describe Empire::CapitalPlan do
  # Exactly what fairland wrote for the development world: six continents, one
  # capital each, then the visitor country it always appends.
  let(:script) do
    <<~SCRIPT
      add 1 1 1 p
      newcap 1 32,12
      add 2 2 2 p
      newcap 2 6,26
      add 3 3 3 p
      newcap 3 5,11
      add 4 4 4 p
      newcap 4 50,4
      add 5 5 5 p
      newcap 5 50,20
      add 6 6 6 p
      newcap 6 32,28
      add 7 visitor visitor v
    SCRIPT
  end

  it "reads one capital per country the script adds as a player" do
    expect(described_class.parse(script).map(&:to_h)).to eq([
      { number: 1, x: 32, y: 12 },
      { number: 2, x: 6, y: 26 },
      { number: 3, x: 5, y: 11 },
      { number: 4, x: 50, y: 4 },
      { number: 5, x: 50, y: 20 },
      { number: 6, x: 32, y: 28 }
    ])
  end

  it "leaves out the visitor country, which gets no capital" do
    expect(described_class.parse(script).map(&:number)).not_to include(7)
  end

  it "ignores an add whose status is not player, even with a newcap line" do
    plan = described_class.parse("add 9 spectator spectator v\nnewcap 9 1,1\n")

    expect(plan).to be_empty
  end

  it "reads a negative coordinate, which Empire's origin allows" do
    plan = described_class.parse("add 1 1 1 p\nnewcap 1 -4,-2\n")

    expect(plan.first.to_h).to eq({ number: 1, x: -4, y: -2 })
  end

  it "returns nothing for an empty script rather than raising" do
    expect(described_class.parse("")).to be_empty
  end
end
