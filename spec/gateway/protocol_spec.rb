require_relative "../../gateway/lib/empire"

RSpec.describe Empire::Protocol do
  # R-2
  describe ".parse_line" do
    it "reads the output ID as a base-36 integer" do
      expect(described_class.parse_line("6 0 640").id).to eq(6)
    end

    it "names the ID" do
      expect(described_class.parse_line("6 0 640").name).to eq(:prompt)
    end

    it "reads an ID above 9, which the server writes as a letter" do
      # C_EXECUTE is 12, so it arrives as "c".
      line = described_class.parse_line("c /usr/local/etc/empire/newcap_script")

      expect(line.name).to eq(:execute)
      expect(line.text).to eq("/usr/local/etc/empire/newcap_script")
    end

    it "keeps everything after the first space as the text, spaces included" do
      expect(described_class.parse_line("1 World size is 64 by 32.").text)
        .to eq("World size is 64 by 32.")
    end

    it "accepts a line whose text is empty, which is how a blank line arrives" do
      line = described_class.parse_line("1 ")

      expect(line.name).to eq(:data)
      expect(line.text).to eq("")
    end

    it "treats an ID it does not know as ordinary output" do
      line = described_class.parse_line("z something new")

      expect(line.name).to eq(:unknown)
      expect(line.kind).to eq(:data)
    end

    it "rejects a line with no ID separator" do
      expect { described_class.parse_line("nonsense") }
        .to raise_error(Empire::ProtocolError)
    end

    it "rejects a line whose ID is not a base-36 number" do
      expect { described_class.parse_line("! text") }
        .to raise_error(Empire::ProtocolError)
    end
  end

  # R-2
  describe ".parse_prompt" do
    it "reads minutes used and BTUs left" do
      prompt = described_class.parse_prompt("3 512")

      expect(prompt.minutes).to eq(3)
      expect(prompt.btus).to eq(512)
    end

    it "ignores anything after a further space, as the protocol requires" do
      prompt = described_class.parse_prompt("3 512 something a future server adds")

      expect(prompt.minutes).to eq(3)
      expect(prompt.btus).to eq(512)
    end

    it "returns nil rather than raising when the text will not parse" do
      expect(described_class.parse_prompt("not a prompt")).to be_nil
      expect(described_class.parse_prompt("")).to be_nil
    end
  end

  # R-2
  describe ".decode_text" do
    it "returns a single unhighlighted run for plain text" do
      expect(described_class.decode_text("Wolfpack Empire 4.4.1"))
        .to eq([ { text: "Wolfpack Empire 4.4.1", highlight: false } ])
    end

    it "splits shift-out and shift-in into highlighted runs" do
      expect(described_class.decode_text("a\x0eb\x0fc"))
        .to eq([
          { text: "a", highlight: false },
          { text: "b", highlight: true },
          { text: "c", highlight: false }
        ])
    end

    it "closes an unterminated highlight at the end of the line" do
      expect(described_class.decode_text("a\x0eb"))
        .to eq([
          { text: "a", highlight: false },
          { text: "b", highlight: true }
        ])
    end

    it "expands a tab to the next eight-column stop, not to a fixed width" do
      expect(described_class.plain_text("ab\tc")).to eq("ab      c")
      expect(described_class.plain_text("abcdefg\th")).to eq("abcdefg h")
    end

    it "counts columns across a highlight when expanding tabs" do
      expect(described_class.plain_text("a\x0eb\x0f\tc")).to eq("ab      c")
    end

    it "drops the bell and other control characters" do
      expect(described_class.plain_text("ding\adong")).to eq("dingdong")
    end

    it "returns no runs for empty text" do
      expect(described_class.decode_text("")).to eq([])
    end
  end

  # R-2
  describe "decoding real server output" do
    # A map window dumped by a player with the highlight flag set. The player's
    # own sectors arrive between shift-out and shift-in, so "mine" and "merely
    # known" are distinguishable without asking the server anything else.
    let(:map_row) do
      path = File.expand_path("../fixtures/empire/player-map-window.txt", __dir__)
      File.read(path).lines.find { |line| line.include?("\x0e") }
    end

    it "marks only the player's own sectors as highlighted" do
      runs = described_class.decode_text(map_row.chomp)

      expect(runs.select { |run| run[:highlight] }.map { |run| run[:text] })
        .to eq([ "c", "c" ])
    end

    it "loses nothing but the highlight markers" do
      expect(described_class.plain_text(map_row.chomp))
        .to eq("   0 . - - c c - - 0")
    end
  end
end
