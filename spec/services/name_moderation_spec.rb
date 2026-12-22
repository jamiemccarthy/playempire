require "rails_helper"

# R-48
RSpec.describe NameModeration, type: :service do
  before do
    Word.create!(kind: :replaceable, word: "damn")
    Word.create!(kind: :serious, word: "bastard")
  end

  def refusal(line) = described_class.refusal(line)

  def at_question(question, command: "name")
    EmpireSession.from_gateway(
      "id" => "s1", "phase" => "playing", "awaiting" => "argument",
      "question" => question, "command" => command
    )
  end

  describe "an answer to a question" do
    it "refuses a masked answer to name's Name? question" do
      expect(described_class.refusal("damn fine boat", session: at_question("Name? "))).to be_present
    end

    it "takes the whole answer as the name, as Empire does" do
      expect(described_class.refusal("Fine bastard", session: at_question("Name? "))).to be_present
      expect(described_class.refusal("Fine Victory", session: at_question("Name? "))).to be_nil
    end

    it "recognises name however it was abbreviated" do
      expect(described_class.refusal("damn", session: at_question("Name? ", command: "nam"))).to be_present
    end

    it "leaves the answer to name's ship question alone" do
      expect(described_class.refusal("damn", session: at_question("Ship(s)? "))).to be_nil
    end

    it "leaves answers to other commands' questions alone" do
      expect(described_class.refusal("damn", session: at_question("Name? ", command: "move"))).to be_nil
    end

    it "doesn't read an answer that looks like a name command as one" do
      expect(described_class.refusal("name 12 damn", session: at_question("<127.0: c 0,0> ", command: "move")))
        .to be_nil
    end

    it "leaves a name-clearing '~' alone" do
      expect(described_class.refusal("~", session: at_question("Name? "))).to be_nil
    end
  end

  it "refuses a name carrying a replaceable word" do
    expect(refusal("name 12 damn")).to be_present
  end

  it "refuses a name carrying a serious word" do
    expect(refusal("name 12 BASTARD")).to be_present
  end

  it "refuses a name with a word that begins with a listed one, whatever follows it" do
    expect(refusal("name 12 damn2")).to be_present
    expect(described_class.refusal("Fine bastards", session: at_question("Name? "))).to be_present
    expect(refusal("name 12 goddamn")).to be_nil
  end

  it "lets a clean name through" do
    expect(refusal("name 12 Victory")).to be_nil
  end

  it "catches the shortest abbreviation Empire resolves to name" do
    expect(refusal("nam 12 damn")).to be_present
  end

  it "leaves a too-short abbreviation alone, as the server would call it ambiguous" do
    expect(refusal("na 12 damn")).to be_nil
  end

  it "leaves commands that are not name alone" do
    expect(refusal("move 12 34")).to be_nil
    expect(refusal("census")).to be_nil
  end

  it "leaves a name-clearing '~' alone" do
    expect(refusal("name 12 ~")).to be_nil
  end

  it "leaves a name command with no name at all alone" do
    expect(refusal("name 12")).to be_nil
  end
end
