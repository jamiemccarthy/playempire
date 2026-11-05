module EmpireCommands
  # Splits a typed line into words the way Empire's `parse()` does
  # (src/lib/gen/parse.c): whitespace separates words except inside double
  # quotes, and the quotes themselves are dropped, so `declare war "New
  # Sylvania"` has three words after the command. Conditions (`?`) and
  # redirection are left in the words; the help pane doesn't read them.
  module LineWords
    def self.split(line) = spans(line).map(&:first)

    # Each word with the range of the line it was typed in, quotes included,
    # so one word can be replaced and the rest of the line left as typed.
    def self.spans(line)
      spans = []
      word = nil
      start = nil
      quoted = false

      line.to_s.each_char.with_index do |char, i|
        if char == '"'
          quoted = !quoted
          word ||= +""
          start ||= i
        elsif !quoted && char.match?(/\s/)
          spans << [ word, start...i ] if word
          word = nil
          start = nil
        else
          (word ||= +"") << char
          start ||= i
        end
      end
      spans << [ word, start...line.to_s.length ] if word
      spans
    end

    # Whether the line ends inside a quote, so its last word is still being typed.
    def self.open_quote?(line) = line.to_s.count('"').odd?
  end
end
