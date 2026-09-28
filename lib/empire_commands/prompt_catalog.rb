# frozen_string_literal: true

require "json"
require "yaml"

module EmpireCommands
  # The checked-in list of every question a player can be asked mid-command
  # (prompt_catalog.yml), each with a sample of the exact text the server
  # prints, or a reason it is left untranslated. A plain Ruby class with no
  # Rails dependency.
  #
  # `PromptInventory` finds the questions in the C source; this is the copy
  # that lives in the repo, so the coverage spec can check every sample
  # against `PromptTranslator` without the C checkout. `bin/empire-prompts
  # sync` rewrites the file from the source, keeping every sample and reason
  # already written.
  class PromptCatalog
    PATH = File.expand_path("prompt_catalog.yml", __dir__)

    # `samples` are questions exactly as the server prints them, trailing
    # space included. `command` is the command word to translate them with,
    # for a question several commands share; nil uses the first of
    # `commands`. `untranslated` says why a question has no rule.
    Entry = Data.define(:file, :format, :commands, :command, :samples, :untranslated) do
      def key = "#{file} #{format}"
      def translate_with = command || commands.first
    end

    HEADER = <<~YAML
      # Every question a player can be asked partway through an Empire command,
      # found in the Wolfpack Empire 4.4.1 C source by EmpireCommands::PromptInventory.
      # One entry per prompt format per file.
      #
      #   format        the C format string, escapes as written in the source
      #   commands      the commands that reach it (empty for shared code in subs/)
      #   samples       the question exactly as the server prints it, with
      #                 plausible values in place of each % directive
      #   command       the command word to translate the samples with, when
      #                 not the first of `commands`
      #   untranslated  why the question deliberately has no plain-English rule
      #
      # spec/lib/empire_commands/prompt_catalog_spec.rb checks that every sample
      # has a rule in PromptTranslator or the entry says why not. Regenerate the
      # list with `bin/empire-prompts sync`, which keeps samples and reasons.
    YAML

    def self.load(path = PATH)
      rows = YAML.safe_load_file(path) || []
      rows.map do |row|
        Entry.new(
          file: row.fetch("file"), format: row.fetch("format"), commands: row["commands"] || [],
          command: row["command"], samples: row["samples"] || [], untranslated: row["untranslated"]
        )
      end
    end

    # The catalog rebuilt from `inventory` (PromptInventory entries), keeping
    # what `existing` already says about each question. A format with no %
    # directive gets itself as its sample.
    def self.sync(inventory, existing)
      known = existing.to_h { |entry| [ entry.key, entry ] }
      inventory.select(&:player).flat_map do |found|
        found.formats.map do |format|
          old = known["#{found.file} #{format}"]
          Entry.new(
            file: found.file, format: format, commands: found.commands, command: old&.command,
            samples: old && !old.samples.empty? ? old.samples : literal_sample(format),
            untranslated: old&.untranslated
          )
        end
      end.uniq(&:key)
    end

    def self.literal_sample(format)
      return [] if format.gsub("%%", "").include?("%")

      [ format.gsub("%%", "%").gsub('\\"', '"').gsub("\\\\", "\\") ]
    end

    def self.dump(entries)
      body = entries.map do |entry|
        lines = [ "- file: #{entry.file}", "  format: #{entry.format.to_json}" ]
        lines << "  commands: [#{entry.commands.join(', ')}]"
        lines << "  command: #{entry.command}" if entry.command
        if entry.samples.any?
          lines << "  samples:"
          entry.samples.each { |sample| lines << "    - #{sample.to_json}" }
        end
        lines << "  untranslated: #{entry.untranslated.to_json}" if entry.untranslated
        lines.join("\n")
      end
      "#{HEADER}\n#{body.join("\n\n")}\n"
    end
  end
end
