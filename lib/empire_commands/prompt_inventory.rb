# frozen_string_literal: true

module EmpireCommands
  # Every place in Empire's C source that stops a command to ask the player a
  # question, read straight from a checkout of the server source. A plain Ruby
  # class with no Rails dependency.
  #
  # EmpireFiles runs it to make the list of questions PromptCatalog reads.
  #
  # A question is found by its call to one of the functions that read a line
  # from the player (READERS). Its key is the file and the prompt's C format
  # string rather than the line number, so that it survives edits above it.
  # A prompt passed in a variable is traced back to the sprintf calls that
  # fill that variable in the same function; a prompt the reader builds for
  # itself (snxtitem with a NULL prompt, natarg's own) is listed under the
  # reader's file.
  class PromptInventory
    Entry = Data.define(:key, :file, :line, :function, :reader, :formats, :commands, :player) do
      def to_s = "#{file}:#{line} #{function} #{reader} #{formats.map(&:inspect).join(' | ')}"
    end

    # Function name => the index of its prompt argument.
    READERS = {
      "getstring" => 0, "ugetstring" => 0, "getstarg" => 1, "onearg" => 1,
      "whatitem" => 1, "confirm" => 0, "askyn" => 0, "natarg" => 1,
      "natargp" => 1, "snxtitem" => 3
    }.freeze

    # Files whose only questions are the gateway's to answer, or which hold
    # the readers themselves rather than a question.
    SKIPPED_FILES = %w[
      subs/getstring.c subs/getstarg.c subs/onearg.c subs/askyn.c subs/getele.c subs/pr.c
    ].freeze

    # Commands the gateway answers itself, so their questions never reach a
    # player (gateway/lib/empire/interceptions.rb).
    INTERCEPTED = %w[telegram announce flash wall pray wire players country change info help apropos].freeze

    def self.extract(root)
      new(root).entries
    end

    # Each question a player can reach, once per file that asks it: the file,
    # the prompt's C format string with its escapes as written, and the
    # commands that reach it (none for code in subs/ that commands share).
    def self.questions(root)
      extract(root).select(&:player).flat_map do |entry|
        entry.formats.map { |format| { file: entry.file, format: format, commands: entry.commands } }
      end.uniq { |question| question.values_at(:file, :format) }
    end

    def initialize(root)
      @root = root
    end

    def entries
      commands = command_table
      files.flat_map { |path| entries_in(path, commands) }
    end

    private

    def files
      Dir.glob(File.join(@root, "{commands,subs}", "*.c")).sort
         .reject { |path| SKIPPED_FILES.include?(relative(path)) }
    end

    def relative(path) = path.delete_prefix("#{@root}/")

    def entries_in(path, commands)
      source = File.read(path)
      file = relative(path)
      functions = function_starts(source)
      reached_by = commands_in(file, functions, commands)

      calls(source).filter_map do |reader, args, offset|
        prompt = args[READERS.fetch(reader)]
        next if prompt.nil?

        line = source[0, offset].count("\n") + 1
        function = functions.select { |start, _| start <= offset }.last&.last
        formats = formats_for(prompt, source, functions, offset)
        next if formats.empty?

        names = file.start_with?("commands/") ? (reached_by.fetch(function, nil) || reached_by.fetch(:file)) : []
        reachable = names.reject { |name| commands[name][:hidden] || INTERCEPTED.include?(name) }
        Entry.new(
          key: "#{file} #{formats.first}", file: file, line: line, function: function, reader: reader,
          formats: formats, commands: reachable, player: !file.start_with?("commands/") || reachable.any?
        )
      end
    end

    # [reader, [argument source text, ...], offset] for each reader call.
    def calls(source)
      found = []
      source.scan(/\b(#{READERS.keys.join("|")})\s*\(/o) do
        reader = Regexp.last_match(1)
        offset = Regexp.last_match.begin(0)
        line_start = (source.rindex("\n", offset - 1) || -1) + 1
        next if line_start == offset # a definition, which starts its line
        args = split_args(source, Regexp.last_match.end(0))
        found << [ reader, args, offset ]
      end
      found
    end

    # Top-level comma-separated arguments of the call whose "(" ends at `from`.
    def split_args(source, from)
      depth = 0
      args = [ +"" ]
      quoted = nil
      i = from
      while i < source.length
        char = source[i]
        if quoted
          args.last << char
          if char == "\\"
            args.last << source[i + 1]
            i += 1
          elsif char == quoted
            quoted = nil
          end
        elsif char == '"' || char == "'"
          quoted = char
          args.last << char
        elsif char == "("
          depth += 1
          args.last << char
        elsif char == ")"
          break if depth.zero?

          depth -= 1
          args.last << char
        elsif char == "," && depth.zero?
          args << +""
        else
          args.last << char
        end
        i += 1
      end
      args.map(&:strip)
    end

    # The C format strings a prompt argument can be. A literal is itself. A
    # variable is whatever the same function assigns or sprintf's into it,
    # followed through one variable copied to another; a function parameter
    # is whatever the same file's callers pass for it. NULL means the reader's
    # own default, which the reader's own file lists. Anything else untraced
    # comes back as "<untraced: expression>" so the listing shows it.
    def formats_for(prompt, source, functions, offset, depth = 0)
      return [ literal(prompt) ] if prompt.start_with?('"')
      return [] if prompt == "NULL" || prompt == "0"

      name = prompt[/\A\w+\z/]
      return [ "<untraced: #{prompt}>" ] unless name && depth < 4

      start, function = functions.select { |pos, _| pos <= offset }.last || [ 0, nil ]
      finish = functions.map(&:first).find { |pos| pos > offset } || source.length
      body = source[start...finish]
      word = Regexp.escape(name)
      string = /"(?:[^"\\]|\\.)*"/

      found = body.scan(/\bs?n?printf\s*\(\s*#{word}\s*,(?:\s*sizeof\([^)]*\)\s*,)?\s*((?:#{string}\s*)+)/)
                  .map { |(lits)| literal(lits) }
      body.scan(/(?<![=!<>])\b#{word}\s*=(?!=)\s*([^;]+);/) do |(rhs)|
        if rhs.start_with?('"') || rhs.include?("?")
          found.concat(rhs.scan(/(?:#{string}\s*)+/).map { |lits| literal(lits) })
        elsif (other = rhs.strip[/\A\w+\z/]) && other != name
          found.concat(formats_for(other, source, functions, offset, depth + 1).grep_v(/\A<untraced/))
        end
      end
      # A reader handing its caller's prompt on to another reader: the
      # callers' prompts are listed where they are written.
      return [] if found.empty? && READERS.key?(function)

      found.concat(from_callers(name, function, start, source, functions, depth)) if found.empty?
      found.empty? ? [ "<untraced: #{prompt}>" ] : found.uniq
    end

    # When `name` is a parameter of `function`, what this file's calls to
    # `function` pass for it.
    def from_callers(name, function, start, source, functions, depth)
      return [] if function.nil?

      signature = source[start...source.index("{", start)]
      params = split_args(signature, signature.index("(") + 1)
      index = params.index { |param| param[/\w+\z/] == name }
      return [] unless index

      found = []
      source.scan(/\b#{Regexp.escape(function)}\s*\(/) do
        call_at = Regexp.last_match.begin(0)
        line_start = (source.rindex("\n", call_at - 1) || -1) + 1
        next if line_start == call_at # the definition itself

        arg = split_args(source, Regexp.last_match.end(0))[index]
        found.concat(formats_for(arg, source, functions, call_at, depth + 1).grep_v(/\A<untraced/)) if arg
      end
      found
    end

    # A C string literal, adjacent pieces joined, escapes left as written.
    def literal(text)
      text.scan(/"((?:[^"\\]|\\.)*)"/).flatten.join
    end

    # [[offset, name], ...] for each function definition: Empire writes the
    # name at the start of the line after the return type.
    def function_starts(source)
      starts = []
      source.scan(/^([a-z_]\w*)\(/) { starts << [ Regexp.last_match.begin(0), Regexp.last_match(1) ] }
      starts
    end

    # Which command names reach each c_ function in this file; [:file] holds
    # all of them, for questions asked from a helper function in the file.
    def commands_in(file, functions, commands)
      by_function = {}
      defined = functions.map(&:last)
      commands.each do |name, row|
        (by_function[row[:function]] ||= []) << name if defined.include?(row[:function])
      end
      by_function[:file] = by_function.values.flatten.uniq
      by_function
    end

    # name => { function:, hidden: } from src/lib/player/empmod.c. Hidden
    # commands are the ones no player can run: deity-only (GOD), the
    # server's test command (TESTING), and execute (EXEC), which the gateway
    # refuses.
    def command_table
      text = File.read(File.join(@root, "player", "empmod.c"))
      text.scan(/\{"(\w+)(?:[^"\\]|\\.)*"(?:\s*"(?:[^"\\]|\\.)*")*,\s*[^,]+,\s*(\w+),\s*[^,]+,\s*([^}]+)\}/).to_h do |name, function, permit|
        [ name, { function: function, hidden: %w[GOD TESTING EXEC].include?(permit.strip) } ]
      end
    end
  end
end
