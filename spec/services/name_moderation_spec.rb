require "rails_helper"

# R-48
RSpec.describe NameModeration, type: :service do
  before do
    Word.create!(kind: :replaceable, word: "damn")
    Word.create!(kind: :serious, word: "bastard")
  end

  def refusal(line) = described_class.refusal(line)

  it "refuses a name carrying a replaceable word" do
    expect(refusal("name 12 damn")).to be_present
  end

  it "refuses a name carrying a serious word" do
    expect(refusal("name 12 BASTARD")).to be_present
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
