module Empire
  # Decodes `map` and `bmap` output into `{x:, y:, char:, mine:}` cells — see
  # `PLAN.md` §2.5.1. Unlike command prose, this is a direct rendering of a
  # byte array, one printable character per stored sector, framed by a
  # coordinate ruler: self-describing and lossless, so there is exactly one
  # way to read it back.
  #
  # `char` is exactly the byte Empire printed: a `sect-chr` mnemonic for
  # terrain, an uppercase letter for a ship/plane/land unit, `N` for a nuke,
  # or `?` for a sector that is known but concealed (`map_char()` in
  # `maps.c`). A blank cell (never seen, or off the grid's checkerboard —
  # every sector has x+y even) is simply absent from the result. Giving
  # `char` a meaning is Map.legend's job for terrain, or the caller's for a
  # unit letter.
  #
  # `mine` is true only for a cell `map` printed highlighted — the `h` flag
  # asks the server to do that for the player's own sectors. `bmap` never
  # highlights.
  module Map
    # Raised when a header's own columns don't carry enough information to
    # resolve x's sign — see .column_x_values.
    class AmbiguousHeader < StandardError; end

    # Turns a Session#run batch's lines back into the text .parse expects,
    # re-inserting the shift-out/shift-in bytes Protocol.decode_text already
    # stripped out of each run. Empire::Xdump.raw_text doesn't need this step
    # because nothing it parses is ever highlighted; a map's own highlight
    # bit is the point.
    def self.raw_text(batch)
      batch[:lines].map { |line|
        line[:runs].map { |run|
          run[:highlight] ? "#{Protocol::SHIFT_OUT}#{run[:text]}#{Protocol::SHIFT_IN}" : run[:text]
        }.join
      }.join("\n")
    end

    # `sect-chr`'s mnemonic character for each sector type, from a decoded
    # `sect-chr` dump (Xdump::Decoder#decode("sect-chr", ...)). A unit letter
    # or `?` on the grid has no entry here — sect-chr only knows terrain.
    def self.legend(sect_chr_records)
      sect_chr_records.to_h { |record| [ record[:mnem], record[:name] ] }
    end

    # The output is the two-line coordinate ruler, one row per y (each
    # `%4d <grid> %d`), then the ruler again as a closing border.
    def self.parse(text)
      lines = text.to_s.each_line(chomp: true).to_a
      return [] if lines.size < 4

      gutter = lines[0][/\A */].length
      width = lines[0].length - gutter
      xs = column_x_values(lines[0], lines[1], gutter, width)

      lines[2..-3].flat_map { |row| parse_row(row, gutter, width, xs) }
    end

    def self.parse_row(row, gutter, width, xs)
      y = Integer(row[/-?\d+/])
      columns = flatten_runs(Protocol.decode_text(row))

      columns[gutter, width].each_with_index.filter_map { |(char, highlight), i|
        next if char == " "

        { x: xs[i], y: y, char: char, mine: highlight }
      }
    end
    private_class_method :parse_row

    def self.flatten_runs(runs)
      runs.flat_map { |run| run[:text].each_char.map { |char| [ char, run[:highlight] ] } }
    end
    private_class_method :flatten_runs

    # Each column prints x as two digits: sign folded into the first ('-'
    # for a single-digit negative, otherwise the tens digit of |x|) so a
    # magnitude of 10 or more looks the same whether x is positive or
    # negative (`border()` in `border.c`). Resolving it needs one column
    # whose sign is unambiguous — literally dashed, or the "00" at x=0 — and
    # then every other column is that column's x plus its distance from it,
    # since a row is always consecutive integers left to right.
    #
    # A window that never touches -9..9 carries no such column. Fall back to
    # the direction between the first two columns' magnitudes: adjacent
    # values a window apart by 1 in the same direction as x means positive
    # (magnitude rising), the far side of zero means negative (magnitude
    # falling).
    def self.column_x_values(tens_row, units_row, gutter, width)
      magnitude_of = ->(i) {
        tens = tens_row[gutter + i]
        units = units_row[gutter + i].to_i
        tens == "-" ? units : tens.to_i * 10 + units
      }

      anchor = (0...width).find { |i|
        tens_row[gutter + i] == "-" || (tens_row[gutter + i] == "0" && units_row[gutter + i] == "0")
      }

      if anchor
        anchor_x = tens_row[gutter + anchor] == "-" ? -magnitude_of.call(anchor) : 0
      else
        raise AmbiguousHeader, "map header is too narrow to resolve x without a zero or dash column" if width < 2

        first, second = magnitude_of.call(0), magnitude_of.call(1)
        unless (second - first).abs == 1
          raise AmbiguousHeader, "map header columns are not consecutive (#{first}, #{second})"
        end

        anchor = 0
        anchor_x = second > first ? first : -first
      end

      Array.new(width) { |i| anchor_x + (i - anchor) }
    end
    private_class_method :column_x_values
  end
end
