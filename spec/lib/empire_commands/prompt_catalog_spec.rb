# frozen_string_literal: true

require "rails_helper"

# Every question a player can be asked mid-command is either translated or
# says why not. The samples are the questions exactly as the server prints
# them, so each one checks its rule against real server text.
# R-62
RSpec.describe EmpireCommands::PromptCatalog do
  catalog = described_class.load

  catalog.each do |entry|
    if entry.untranslated
      it "leaves #{entry.key.inspect} untranslated, with a reason" do
        expect(entry.untranslated).to be_present
        entry.samples.each do |sample|
          expect(EmpireCommands::PromptTranslator.translate(sample, command: entry.translate_with)).to be_nil
        end
      end
    else
      it "translates #{entry.key.inspect}" do
        expect(entry.samples).not_to be_empty, "add a sample of the server's exact text to prompt_catalog.yml"

        entry.samples.each do |sample|
          translation = EmpireCommands::PromptTranslator.translate(sample, command: entry.translate_with)
          expect(translation).not_to be_nil, "no rule matches #{sample.inspect}"
          expect(translation.meaning).to be_present
          expect(translation.hint).to be_present
        end
      end
    end
  end

  # Needs the server source next to this repo; the catalog above does not.
  describe "against the C source" do
    source = ENV.fetch("EMPSERVER_SRC", Rails.root.join("../empserver-docker/src/lib").to_s)

    it "lists every question a player can reach, and nothing else" do
      skip "the empserver-docker checkout is not at #{source}" unless Dir.exist?(source)

      inventory = EmpireCommands::PromptInventory.extract(source)
      expected = described_class.sync(inventory, []).map(&:key)

      expect(catalog.map(&:key)).to match_array(expected),
        "run bin/empire-prompts sync, then add samples for anything it reports added"
    end
  end
end
