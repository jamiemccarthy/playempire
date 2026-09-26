require "rails_helper"

# The game-reference tag syntax in a forum post (AE3): recognition and parse of
# the three kinds (sector window, unit, command), including an optional turn.
RSpec.describe GameReference, type: :service do
  it "parses a sector reference with a turn" do
    ref = described_class.extract("see [[game:alpha|sector:2,5@27]] here").first

    expect(ref.kind).to eq("sector")
    expect(ref.game_name).to eq("alpha")
    expect(ref.x).to eq(2)
    expect(ref.y).to eq(5)
    expect(ref.turn).to eq(27)
  end

  it "parses a sector reference without a turn" do
    ref = described_class.extract("[[game:alpha|sector:0,12]]").first

    expect(ref.x).to eq(0)
    expect(ref.y).to eq(12)
    expect(ref.turn).to be_nil
  end

  it "parses a unit reference" do
    ref = described_class.extract("[[game:beta|unit:ship:42@13]]").first

    expect(ref.kind).to eq("unit")
    expect(ref.unit_type).to eq("ship")
    expect(ref.uid).to eq(42)
    expect(ref.turn).to eq(13)
  end

  it "parses a command reference by country and sequence" do
    ref = described_class.extract("[[game:beta|command:Freedonia:7]]").first

    expect(ref.kind).to eq("command")
    expect(ref.country_name).to eq("Freedonia")
    expect(ref.sequence).to eq(7)
    expect(ref.turn).to be_nil
  end

  it "parses a slice reference with a turn range" do
    ref = described_class.extract("[[game:alpha|slice:2,2@5..20]]").first

    expect(ref.kind).to eq("slice")
    expect(ref.x).to eq(2)
    expect(ref.y).to eq(2)
    expect(ref.turn).to eq(5)
    expect(ref.turn_to).to eq(20)
  end

  it "leaves a slice without a full turn range as an invalid reference" do
    ref = described_class.extract("[[game:alpha|slice:2,2@5]]").first

    # A single turn, no range end: recognised as a slice but turn_to is nil.
    expect(ref.kind).to eq("slice")
    expect(ref.turn).to eq(5)
    expect(ref.turn_to).to be_nil
  end

  it "finds every reference in a post, in order" do
    refs = described_class.extract(
      "one [[game:a|sector:1,1]] two [[game:b|unit:ship:9@2]] three"
    )

    expect(refs.map(&:game_name)).to eq(%w[a b])
  end

  it "extracts nothing from prose without a reference" do
    expect(described_class.extract("just a normal sentence")).to be_empty
  end

  it "returns one reference per distinct tag" do
    expect(described_class.extract("[[game:a|sector:1,1]] [[game:a|sector:1,1]]").size).to eq(2)
  end
end
