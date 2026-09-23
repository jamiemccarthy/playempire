require "rails_helper"

RSpec.describe Command, type: :model do
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let(:country) { FactoryBot.create(:country, game: game) }
  let(:output) { [ { kind: "data", runs: [ { text: "ok", highlight: false } ] } ] }

  def valid_attrs
    {
      game: game, country: country, sequence: 1,
      issued_at: Time.current, turn: 3,
      command: "move 5 5", output: described_class.gzip(JSON.generate(output))
    }
  end

  it "stores and reads back the paired output" do
    record = described_class.create!(valid_attrs)

    expect(record.parsed_output).to eq(JSON.parse(JSON.generate(output)))
  end

  it "orders a country's commands by sequence, unique per (game, country)" do
    described_class.create!(valid_attrs)

    dup = valid_attrs.merge(sequence: 1)
    expect { described_class.create!(dup) }.to raise_error(ActiveRecord::RecordInvalid, /Sequence/)
  end

  it "requires command, issued_at and output" do
    expect { described_class.create!(valid_attrs.merge(command: "")) }
      .to raise_error(ActiveRecord::RecordInvalid, /Command can't be blank/i)
    expect { described_class.create!(valid_attrs.merge(issued_at: nil)) }
      .to raise_error(ActiveRecord::RecordInvalid, /Issued at can't be blank/i)
    expect { described_class.create!(valid_attrs.merge(output: nil)) }
      .to raise_error(ActiveRecord::RecordInvalid, /Output can't be blank/i)
  end

  it "defaults a forwarded command to kind command" do
    expect(described_class.create!(valid_attrs).command?).to be(true)
  end

  it "marks an intercepted command" do
    record = described_class.create!(valid_attrs.merge(kind: :intercepted))
    expect(record.intercepted?).to be(true)
  end
end
