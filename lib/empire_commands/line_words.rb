module EmpireCommands
  # Splits a typed line into words the way Empire's `parse()` does
  # (src/lib/gen/parse.c): whitespace separates words except inside double
  # quotes, and the quotes themselves are dropped, so `declare war "New
  # Sylvania"` has three words after the command. Conditions (`?`) and
  # redirection are left in the words; the help pane doesn't read them.
  module LineWords
    def self.split(line)
      words = []
      word = nil
      quoted = false

      line.to_s.each_char do |char|
        if char == '"'
          quoted = !quoted
          word ||= +""
        elsif !quoted && char.match?(/\s/)
          words << word if word
          word = nil
        else
          (word ||= +"") << char
        end
      end
      words << word if word
      words
    end

    # Whether the line ends inside a quote, so its last word is still being typed.
    def self.open_quote?(line) = line.to_s.count('"').odd?
  end
end
