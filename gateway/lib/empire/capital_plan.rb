module Empire
  # Where fairland decided each country's capital goes.
  #
  # `fairland` builds the world and then writes a script of `add` and `newcap`
  # lines naming a capital per continent. The coordinates exist nowhere else:
  # they are chosen while the continents are grown and are not written into the
  # game data, so once the script is gone the placement can only be guessed at.
  #
  # The gateway parses that script rather than running it. Running it would
  # mean `execute`, which asks the *client* to read the file and hands the
  # server whatever it streams back — and the script's `add` lines carry
  # fairland's placeholder passwords ("add 1 1 1 p"), which must never become
  # real ones. So the coordinates are taken and the passwords are not.
  module CapitalPlan
    Capital = Struct.new(:number, :x, :y, keyword_init: true)

    ADD = /\A\s*add\s+(?<number>\d+)\s+\S+\s+\S+\s+(?<status>\S+)/i
    NEWCAP = /\A\s*newcap\s+(?<number>\d+)\s+(?<x>-?\d+)\s*,\s*(?<y>-?\d+)/i

    # Returns the capitals in the order the script lists them, which is the
    # order fairland placed the continents.
    #
    # The visitor country the script ends with has no `newcap` line, so it
    # falls out here on its own: a capital is a country that got one.
    def self.parse(text)
      players = text.to_s.lines.filter_map do |line|
        match = ADD.match(line)
        match[:number].to_i if match && match[:status].downcase.start_with?("p")
      end

      text.to_s.lines.filter_map do |line|
        match = NEWCAP.match(line)
        next unless match

        number = match[:number].to_i
        next unless players.include?(number)

        Capital.new(number: number, x: match[:x].to_i, y: match[:y].to_i)
      end
    end

    def self.read(path)
      parse(File.read(path))
    end
  end
end
