# frozen_string_literal: true

require "digest"
require "json"
require "yaml"

module EmpireCommands
  # Every question a player can be asked partway through a command, each with
  # samples of the exact text the server prints, or a reason it is left
  # untranslated. A plain Ruby class with no Rails dependency.
  #
  # The questions are Empire's text, so they are generated and not kept in this
  # repository (EmpireFiles, D-2). What was written here is in
  # prompt_examples.yml: values to put in a question's blanks, which command to
  # translate it as, and why one has no translation. The two are matched by
  # `id`, which names the C file and a digest of the question.
  class PromptCatalog
    QUESTIONS_PATH = File.expand_path("../../config/empire/prompt_questions.json", __dir__)
    EXAMPLES_PATH = File.expand_path("prompt_examples.yml", __dir__)

    # A blank in a C format string, or %% for a percent sign.
    BLANK = /%(?:%|[-+ 0#]*\d*(?:\.\d+)?[hlz]*[a-zA-Z])/

    # `samples` are questions exactly as the server prints them, trailing
    # space included. `command` is the command word to translate them with,
    # for a question several commands share; nil uses the first of
    # `commands`. `untranslated` says why a question has no rule.
    Entry = Data.define(:file, :format, :commands, :command, :samples, :untranslated) do
      def id = PromptCatalog.id(file, format)
      def translate_with = command || commands.first
    end

    def self.id(file, format) = "#{file} #{Digest::SHA256.hexdigest(format)[0, 8]}"

    def self.load(questions: JSON.parse(File.read(QUESTIONS_PATH)).fetch("questions"), examples: self.examples)
      questions.map do |question|
        file, format = question.values_at("file", "format")
        example = examples[id(file, format)] || {}
        Entry.new(file: file, format: format, commands: question.fetch("commands"), command: example["command"],
                  samples: samples(format, example["values"]), untranslated: example["untranslated"])
      end
    end

    # What prompt_examples.yml says, by question id.
    def self.examples = YAML.safe_load_file(EXAMPLES_PATH)

    # The question with each set of values in its blanks. One with no blanks is
    # its own sample.
    def self.samples(format, values)
      sets = values || (blanks(format).zero? ? [ [] ] : [])
      sets.map do |set|
        raise ArgumentError, "#{format.inspect} has #{blanks(format)} blanks, not #{set.size}" if set.size != blanks(format)

        remaining = set.dup
        unescape(format).gsub(BLANK) { |blank| blank == "%%" ? "%" : remaining.shift }
      end
    end

    def self.blanks(format) = format.scan(BLANK).count { |blank| blank != "%%" }

    def self.unescape(format) = format.gsub(/\\(.)/) { { "n" => "\n", "t" => "\t" }.fetch($1, $1) }

    private_class_method :samples, :blanks, :unescape
  end
end
