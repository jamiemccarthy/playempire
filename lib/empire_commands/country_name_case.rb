require_relative "form_parser"
require_relative "line_words"
require_relative "prefix_resolver"

module EmpireCommands
  # Respells a country name typed in the wrong case so Empire finds it. Empire
  # matches a country argument against country names case-sensitively, by the
  # exact name or a prefix of only one name (cnumb in src/lib/common/cnumb.c,
  # reached through natarg in src/lib/subs/natarg.c). So `declare hos
  # snugglepup` gets "Country 'snugglepup' doesn't exist." when the country is
  # Snugglepup. A plain Ruby class with no Rails dependency: the caller passes
  # the game's country names.
  #
  # Only a word in a country argument is touched, found by the command's form
  # (<NAT>, <NATS>, [as-COUNTRY], <CNUM/CNAME>, or a choice offering one of
  # those, as in origin's <SECT|COUNTRY|~>). The word is respelled when
  # Empire would not already take it as typed and, ignoring case, it is
  # exactly one country's name, or else the start of exactly one country's
  # name. Anything else (a number, a sector, a word Empire takes already, a
  # match with two countries) goes through unchanged and Empire decides.
  class CountryNameCase
    COUNTRY_ARGUMENTS = %w[NAT NATS COUNTRY CNUM/CNAME].freeze

    # The questions, asked partway through a command, whose whole answer is
    # read as a country (prompt_catalog.yml). getstring reads an answer as one
    # line, not split into words and with no quotes removed, so the answer is
    # matched whole and respelled without quotes.
    COUNTRY_QUESTIONS = [
      "nation(s)?",                         # subs/snxtitem.c, as declare and report ask it
      "Lend to?",                           # commands/offe.c
      "Share bmap with which country?",     # commands/shar.c
      "New origin (sector or country) :",   # commands/orig.c
      "for which country?"                  # commands/decl.c and zdon.c, deity only
    ].freeze

    class << self
      # line is what the player sent; names the game's country names; question
      # the question Empire is waiting on an answer to, or nil at a command
      # prompt; broke_sanctuary decides which commands the first word can
      # reach, as in the command help pane.
      def correct(line, names:, question: nil, broke_sanctuary: true)
        new(names).correct(line, question:, broke_sanctuary:)
      end
    end

    def initialize(names)
      @names = names.compact
    end

    def correct(line, question:, broke_sanctuary:)
      return answer(line, question) if question

      command = resolve(line, broke_sanctuary)
      return line unless command

      arguments = FormParser.parse(command.form).arguments
      typed = LineWords.spans(line).drop(1)

      replacements = typed.each_with_index.filter_map do |(word, range), i|
        argument = arguments[i] || (arguments.last if arguments.last&.dig(:repeatable))
        next unless argument && country_argument?(argument) && !literal?(argument, word)

        name = respelling(word)
        [ range, quoted(name) ] if name
      end

      replacements.reverse.reduce(line.dup) do |text, (range, name)|
        text[range] = name
        text
      end
    end

    private

    def answer(line, question)
      return line unless COUNTRY_QUESTIONS.include?(question.to_s.strip)

      respelling(line) || line
    end

    def resolve(line, broke_sanctuary)
      prefix = LineWords.split(line).first.to_s.downcase
      return nil if prefix.empty?

      PrefixResolver.resolve(prefix, deity: false, sanctuary: !broke_sanctuary, active: broke_sanctuary)
    rescue PrefixResolver::AmbiguousError
      nil
    end

    def country_argument?(argument)
      alternatives(argument).any? { |name| COUNTRY_ARGUMENTS.include?(name.to_s.sub(/\A.*-/, "")) }
    end

    # A word that is one of the choice's literal words (read's yes and no,
    # written in lower case in the form, unlike a placeholder) is that word,
    # not a country.
    def literal?(argument, word)
      alternatives(argument).any? { |name| name.match?(/\A[a-z]+\z/) && name.casecmp?(word) }
    end

    def alternatives(argument)
      argument[:type] == :choice ? argument[:alternatives] : [ argument[:name] ]
    end

    # The stored spelling for word, or nil to send it as typed. natargp reads
    # a word starting with a digit as a country number, and snxtitem reads
    # anything not starting with a letter as a list or a selector.
    def respelling(word)
      return nil unless word.match?(/\A[A-Za-z]/)
      return nil if empire_takes?(word)

      exact = @names.select { |name| name.casecmp?(word) }
      return exact.first if exact.one?
      return nil if exact.many?

      starts = @names.select { |name| name.downcase.start_with?(word.downcase) }
      starts.first if starts.one?
    end

    # cnumb's own rule: an exact name, or the start of only one name, with case.
    def empire_takes?(word)
      @names.include?(word) || @names.count { |name| name.start_with?(word) } == 1
    end

    # parse() splits on spaces outside quotes, so a name with a space needs them.
    def quoted(name) = name.include?(" ") ? %("#{name}") : name
  end
end
