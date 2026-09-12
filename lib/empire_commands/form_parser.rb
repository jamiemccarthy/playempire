# frozen_string_literal: true

module EmpireCommands
  # Parses an Empire command form string into its command name and ordered
  # arguments. A plain Ruby class with no Rails dependency.
  #
  # Form grammar:
  #   <PLACEHOLDER>           — a required argument
  #   <PLACE1|PLACE2>         — a choice of alternatives
  #   [...]                   — optional content
  #   ...                     — the preceding argument can repeat
  #   word                    — a literal keyword (no angle brackets)
  #   <name?>                 — yes/no flag (question mark suffix)
  #
  # For multi-line forms (e.g. +show+), only the first line is parsed.
  # The remaining lines describe alternative syntaxes that share the same
  # command name.
  class FormParser
    Result = Struct.new(:name, :arguments, keyword_init: true)

    # Argument hash fields:
    #   name         — placeholder name (without brackets) or literal keyword
    #   type         — :placeholder, :literal, or :choice
    #   optional     — true if inside [...]
    #   repeatable   — true if followed by ...
    #   alternatives — array of names (for :choice type only)

    class << self
      def parse(form)
        new(form).parse
      end
    end

    def initialize(form)
      @form = form.split("\n").first
      @pos = 0
    end

    def parse
      name = read_word
      skip_whitespace
      arguments = parse_tokens
      Result.new(name:, arguments:)
    end

    private

    # Parses a sequence of top-level tokens into an array of argument hashes.
    def parse_tokens
      args = []
      while @pos < @form.length
        ch = current_char
        break if ch.nil? || ch == "]"

        if ch == "<"
          args << parse_angle_bracket(optional: false)
        elsif ch == "["
          args.concat(parse_optional_group)
        elsif ch == "."
          consume_repeatable
          apply_repeatable(args)
        elsif ch == "|"
          # Top-level pipe (inside [] but handled by parse_group).
          @pos += 1
        else
          word = read_word
          args << { name: word, type: :literal, optional: false, repeatable: false } unless word.empty?
        end

        skip_whitespace
      end
      args
    end

    def parse_angle_bracket(optional:)
      @pos += 1 # skip <
      content = read_until_char(">")
      @pos += 1 # skip >

      repeatable = check_and_consume_repeatable

      build_argument(content, optional:, repeatable:)
    end

    def parse_optional_group
      @pos += 1 # skip [
      args = parse_group_content
      @pos += 1 # skip ]

      repeatable = check_and_consume_repeatable
      args.each { |a| a[:repeatable] = true } if repeatable
      args
    end

    # Parses the content inside [...]. If the content is a simple choice
    # (alternatives separated by | with no nested angle brackets), returns
    # a single choice argument. Otherwise tokenizes and parses as
    # individual optional arguments.
    def parse_group_content
      content = read_until_char("]")

      branches = split_on_pipe(content)
      if branches.length > 1
        alternatives = branches.map { |b| clean_alternative(b) }
        return [ {
          name: alternatives.first,
          type: :choice,
          optional: true,
          repeatable: false,
          alternatives: alternatives
        } ]
      end

      # No top-level pipe — parse as individual optional arguments.
      sub = FormParser.new(content)
      args = sub.send(:parse_tokens)
      args.each { |a| a[:optional] = true }
      args
    end

    def build_argument(content, optional:, repeatable:)
      if content.include?("|")
        alternatives = split_on_pipe(content).map { |a| clean_alternative(a) }
        {
          name: alternatives.first,
          type: :choice,
          optional: optional,
          repeatable: repeatable,
          alternatives: alternatives
        }
      else
        {
          name: content,
          type: :placeholder,
          optional: optional,
          repeatable: repeatable
        }
      end
    end

    def check_and_consume_repeatable
      return false unless @form[@pos, 3] == "..."
      @pos += 3
      true
    end

    def consume_repeatable
      @pos += 3 if @form[@pos, 3] == "..."
    end

    def apply_repeatable(args)
      return if args.empty?
      args.last[:repeatable] = true
    end

    # Reads a whitespace-delimited word (letters, digits, punctuation except
    # brackets and pipe).
    def read_word
      start = @pos
      while @pos < @form.length
        ch = @form[@pos]
        break if ch =~ /[\s<>\[\]|]/
        @pos += 1
      end
      @form[start...@pos]
    end

    def read_until_char(target)
      start = @pos
      while @pos < @form.length && @form[@pos] != target
        @pos += 1
      end
      @form[start...@pos]
    end

    def skip_whitespace
      @pos += 1 while @pos < @form.length && @form[@pos] =~ /\s/
    end

    def current_char
      @pos < @form.length ? @form[@pos] : nil
    end

    # Splits text on top-level | characters, respecting <> nesting.
    def split_on_pipe(text)
      parts = []
      current = +""
      depth = 0
      i = 0
      while i < text.length
        ch = text[i]
        if ch == "<"
          depth += 1
          current << ch
        elsif ch == ">"
          depth -= 1
          current << ch
        elsif ch == "|" && depth == 0
          parts << current.strip
          current = +""
        else
          current << ch
        end
        i += 1
      end
      parts << current.strip
      parts
    end

    # Strips angle brackets and quotes from an alternative name, but only
    # when they wrap the entire text (not when they appear inside it).
    def clean_alternative(text)
      text = text.strip
      if text.start_with?("<") && text.end_with?(">") && text.count("<") == 1
        text = text[1..-2]
      elsif text.start_with?('"') && text.end_with?('"') && text.length > 1
        text = text[1..-2]
      end
      text
    end
  end
end
