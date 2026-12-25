require "rails_helper"

# The game-reference tag syntax in a forum post: recognition and parse of
# the three kinds (sector window, unit, command), and their options.
# R-50
RSpec.describe GameReference, type: :service do
  it "parses a sector reference with a turn" do
    ref = described_class.extract("see [[game:alpha|sector:2,5|turn:27]] here").first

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
    ref = described_class.extract("[[game:beta|unit:ship:42|turn:13]]").first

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

  it "parses a command reference whose country name has a space" do
    ref = described_class.extract("[[game:beta|command:New Freedonia:7]]").first

    expect(ref.country_name).to eq("New Freedonia")
  end

  it "parses a sector reference with a range of turns" do
    ref = described_class.extract("[[game:alpha|sector:2,2|turn:5..20]]").first

    expect(ref.kind).to eq("sector")
    expect(ref.x).to eq(2)
    expect(ref.y).to eq(2)
    expect(ref.turn).to eq(5)
    expect(ref.turn_to).to eq(20)
  end

  it "parses a size and turns in either order, and gives a sector the usual size when none is asked for" do
    refs = described_class.extract(
      "[[game:a|sector:1,1|size:3|turn:15..35]] [[game:a|sector:1,1|turn:15..35|size:3]] " \
      "[[game:a|sector:1,1|size:10]] [[game:a|sector:1,1|size:2]] [[game:a|sector:1,1]] [[game:a|unit:ship:1]]"
    )

    expect(refs.map { |ref| [ ref.size, ref.turn, ref.turn_to ] })
      .to eq([ [ 3, 15, 35 ], [ 3, 15, 35 ], [ 10, nil, nil ], [ 2, nil, nil ], [ 5, nil, nil ], [ nil, nil, nil ] ])
  end

  it "finds every reference in a post, in order" do
    refs = described_class.extract(
      "one [[game:a|sector:1,1]] two [[game:b|unit:ship:9|turn:2]] three"
    )

    expect(refs.map(&:game_name)).to eq(%w[a b])
  end

  it "extracts nothing from prose without a reference" do
    expect(described_class.extract("just a normal sentence")).to be_empty
  end

  it "parses negative sector coordinates" do
    ref = described_class.extract("[[game:alpha|sector:-3,-12]]").first

    expect(ref.x).to eq(-3)
    expect(ref.y).to eq(-12)
  end

  # A tag that does not fit the grammar exactly is not a reference, so it stays
  # as the literal text the poster typed.
  [
    "[[game:alpha|sector:2`,2|turn:5]]",
    "[[game:alpha|sector:2abc,2]]",
    "[[game:alpha|sector:2]]",
    "[[game:alpha|sector]]",
    "[[game:alpha|sector:2,2|turn:5..2x0]]",
    "[[game:alpha|sector:2,2|turn:5..]]",
    "[[game:alpha|sector:12345,2]]",
    "[[game:alpha|sector:2,2|turn:1234567]]",
    "[[game:alpha|sector:2,2|turn:5..1234567]]",
    "[[game:beta|unit:ship:1234567]]",
    "[[game:beta|command:Freedonia:1234567]]",
    "[[game:alpha|slice:2,2|turn:5..20]]",
    "[[game:alpha|sector:2,2@5]]",
    "[[game:alpha|sector:2,2@5..20]]",
    "[[game:beta|unit:ship:1@5]]",
    "[[game:alpha|sector:2,2|time:5]]",
    "[[game:alpha|sector:2,2|turn:]]",
    "[[game:alpha|sector:2,2|turn:5.20]]",
    "[[game:alpha|sector:2,2|turn:5|turn:6]]",
    "[[game:alpha|sector:2,2|size:1]]",
    "[[game:alpha|sector:2,2|size:11]]",
    "[[game:alpha|sector:2,2|size:03]]",
    "[[game:alpha|sector:2,2|size:3.0]]",
    "[[game:alpha|sector:2,2|size:3|size:4]]",
    "[[game:alpha|sector:2,2|]]",
    "[[game:beta|unit:ship:1|size:3]]",
    "[[game:beta|command:Freedonia:1|size:3]]",
    "[[game:beta|unit:ship:1|turn:5..20]]",
    "[[game:beta|command:Freedonia:1|turn:5..20]]",
    "[[game:beta|unit:ship:1`2]]",
    "[[game:beta|unit:nat:1]]",
    "[[game:beta|unit:ship]]",
    "[[game:beta|command:Freedonia:1`]]",
    "[[game:beta|command:Free  donia:1]]",
    "[[game:beta|command:Free-donia:1]]",
    "[[game:beta|command:7 Seas:1]]",
    "[[game:beta|command:Freedonia]]"
  ].each do |tag|
    it "does not recognize the malformed tag #{tag}" do
      expect(described_class.extract("see #{tag} here")).to be_empty
    end
  end

  it "returns one reference per distinct tag" do
    expect(described_class.extract("[[game:a|sector:1,1]] [[game:a|sector:1,1]]").size).to eq(2)
  end
end
