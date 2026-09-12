# frozen_string_literal: true

# Parses empmod.c to extract the Empire command table.
# Used only by the command_table:generate rake task below.
module EmpireCommands
  class EmpmodParser
    PERMIT_NAMES = {
      "NONVIS" => :NONVIS,
      "SANCT" => :SANCT,
      "NORM" => :NORM,
      "GOD" => :GOD,
      "TESTING" => :TESTING,
      "EXEC" => :EXEC,
      "CAP" => :CAP,
      "MONEY" => :MONEY
    }.freeze

    def initialize(source)
      @source = source
    end

    # Returns an array of hashes: { name:, form:, cost:, c_modifier:, permit_bits: }
    def parse
      entries = []
      in_array = false
      current = +""

      @source.each_line do |line|
        unless in_array
          in_array = true if line.include?("player_coms[] = {")
          next
        end

        break if line.strip.start_with?("};")

        current << line

        if entry_complete?(current)
          entry = parse_entry(current)
          entries << entry if entry
          current = +""
        end
      end

      entries
    end

    # Generates the Ruby source text for command_table.rb.
    def self.generate_ruby(commands, upstream_commit)
      lines = []
      lines << "# Generated from empserver src/lib/player/empmod.c. Do not edit."
      lines << "# Run `bin/rails command_table:generate` to regenerate."
      lines << "# Upstream commit: #{upstream_commit}"
      lines << ""
      lines << "module EmpireCommands"
      lines << "  module CommandTable"
      lines << "    PERMIT_BITS = {"
      lines << "      NONVIS: 1,"
      lines << "      SANCT: 2,"
      lines << "      NORM: 4,"
      lines << "      GOD: 8,"
      lines << "      TESTING: 16,"
      lines << "      EXEC: 32,"
      lines << "      CAP: 64,"
      lines << "      MONEY: 128"
      lines << "    }.freeze"
      lines << ""
      lines << "    Command = Struct.new(:name, :form, :cost, :c_modifier, :permit_bits, keyword_init: true) do"
      lines << "      def permit_mask"
      lines << "        permit_bits.sum { |bit| PERMIT_BITS.fetch(bit) }"
      lines << "      end"
      lines << ""
      lines << "      def testing?"
      lines << "        permit_bits.include?(:TESTING)"
      lines << "      end"
      lines << "    end"
      lines << ""
      lines << "    ALL = ["

      commands.each_with_index do |cmd, idx|
        bits_str = cmd[:permit_bits].map(&:inspect).join(", ")
        permit_bits_str = bits_str.empty? ? "[]" : "[ #{bits_str} ]"
        lines << "      Command.new("
        lines << "        name: #{cmd[:name].inspect},"
        lines << "        form: #{cmd[:form].inspect},"
        lines << "        cost: #{cmd[:cost]},"
        lines << "        c_modifier: #{cmd[:c_modifier]},"
        lines << "        permit_bits: #{permit_bits_str}"
        lines << "      )#{idx < commands.length - 1 ? "," : ""}"
      end

      lines << "    ].freeze"
      lines << "  end"
      lines << "end"
      lines << ""

      lines.join("\n")
    end

    private

    def entry_complete?(text)
      stripped = text.strip
      stripped.end_with?("},") || stripped == "{NULL, 0, NULL, 0, 0}"
    end

    def parse_entry(text)
      # The NULL terminator has no form string.
      return nil if text.include?("NULL")

      quote_start = text.index('"')
      return nil if quote_start.nil?

      form, after_form = parse_c_string(text, quote_start)
      rest = text[after_form..]

      # rest is now: ", COST, c_func, FLAGS, PERMIT},"
      rest = rest.strip.sub(/^,/, "").strip

      parts = rest.split(",").map(&:strip)

      cost = parts.fetch(0).to_i
      flags_str = parts.fetch(2)
      permit_str = parts.fetch(3).gsub(/[}]/, "").strip

      c_modifier = flags_str == "C_MOD"

      permit_bits = if permit_str == "0"
        []
      else
        permit_str.split("+").map(&:strip).map { |name| PERMIT_NAMES.fetch(name) }
      end

      name = form.split(/\s/).first

      {
        name: name,
        form: form,
        cost: cost,
        c_modifier: c_modifier,
        permit_bits: permit_bits
      }
    end

    # Parses a C string literal (possibly concatenated from adjacent literals)
    # starting at text[start], which must be a double quote.
    # Returns [string_value, position_after_closing_quote].
    def parse_c_string(text, start)
      result = +""
      i = start + 1 # skip opening "

      loop do
        while i < text.length
          ch = text[i]
          if ch == "\\"
            next_ch = text[i + 1]
            case next_ch
            when "n" then result << "\n"
            when "t" then result << "\t"
            when '"' then result << '"'
            when "\\" then result << "\\"
            when "0" then result << "\0"
            else result << next_ch
            end
            i += 2
          elsif ch == '"'
            i += 1
            break
          else
            result << ch
            i += 1
          end
        end

        # Skip whitespace to check for string concatenation.
        j = i
        while j < text.length && " \t\r\n".include?(text[j])
          j += 1
        end

        if j < text.length && text[j] == '"'
          i = j + 1 # continue into next literal
        else
          return [ result.freeze, i ]
        end
      end
    end
  end
end

namespace :command_table do
  desc "Generate the Empire command table from empmod.c"
  task generate: :environment do
    source_path = ENV["EMPSERVER_SOURCE"] ||
                  "/Users/jamie/Projects/empserver-docker/src/lib/player/empmod.c"
    output_path = Rails.root.join("lib/empire_commands/command_table.rb")

    unless File.exist?(source_path)
      abort "empmod.c not found: #{source_path}"
    end

    source = File.read(source_path)
    upstream_commit = `git -C #{File.dirname(source_path)} rev-parse HEAD 2>/dev/null`.strip
    if upstream_commit.empty?
      abort "Could not determine upstream git commit in #{File.dirname(source_path)}"
    end

    commands = EmpireCommands::EmpmodParser.new(source).parse

    content = EmpireCommands::EmpmodParser.generate_ruby(commands, upstream_commit)
    File.write(output_path, content)

    puts "Generated #{commands.length} commands in #{output_path}"
    puts "Upstream commit: #{upstream_commit}"
  end
end
