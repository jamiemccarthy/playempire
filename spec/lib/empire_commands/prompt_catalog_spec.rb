# frozen_string_literal: true

require "rails_helper"

# Every question a player can be asked mid-command is either translated or
# says why not. The samples are the questions exactly as the server prints
# them, so each one checks its rule against real server text. The questions
# are generated (EmpireFiles), so an example here can't quote one.
# R-62
RSpec.describe EmpireCommands::PromptCatalog do
  catalog = described_class.load

  catalog.each do |entry|
    if entry.untranslated
      it "leaves #{entry.id.inspect} untranslated, with a reason" do
        expect(entry.untranslated).to be_present
        entry.samples.each do |sample|
          expect(EmpireCommands::PromptTranslator.translate(sample, command: entry.translate_with)).to be_nil
        end
      end
    else
      it "translates #{entry.id.inspect}" do
        expect(entry.samples).not_to be_empty, "add values for #{entry.format.inspect} to prompt_examples.yml"

        entry.samples.each do |sample|
          translation = EmpireCommands::PromptTranslator.translate(sample, command: entry.translate_with)
          expect(translation).not_to be_nil, "no rule matches #{sample.inspect}"
          expect(translation.meaning).to be_present
          expect(translation.hint).to be_present
        end
      end
    end
  end

  it "has no example whose question Empire no longer asks" do
    expect(described_class.examples.keys - catalog.map(&:id)).to be_empty
  end

  it "fills a question's blanks in order, with its escapes and percent signs as the server prints them" do
    questions = [ { "file" => "a.c", "format" => 'Pay %d%% of \\"%-5.5s\\"? ', "commands" => [ "pay" ] } ]
    examples = { described_class.id("a.c", questions.first["format"]) => { "values" => [ [ "10", "rent" ] ] } }

    expect(described_class.load(questions: questions, examples: examples).sole.samples).to eq([ 'Pay 10% of "rent"? ' ])
  end

  it "refuses an example with the wrong number of values" do
    questions = [ { "file" => "a.c", "format" => "Pay %d? ", "commands" => [ "pay" ] } ]
    examples = { described_class.id("a.c", "Pay %d? ") => { "values" => [ [] ] } }

    expect { described_class.load(questions: questions, examples: examples) }.to raise_error(ArgumentError, /1 blanks, not 0/)
  end
end
