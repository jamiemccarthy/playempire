module Empire
  module Xdump
    # Parses one `xdump` response — a header line, zero or more record lines,
    # a footer — into structured Ruby values. This is the wire grammar from
    # `doc/xdump` and nothing else: it does not know what a field *means*,
    # only how to read `intnum | flonum | string | nil` off the line. Giving
    # meaning to a record's fields is Catalog and Decoder's job.
    module Parser
      Dump = Struct.new(:table, :timestamp, :records, keyword_init: true)

      HEADER = /\AXDUMP (?:meta )?(?<table>\S+) (?<timestamp>\d+)\z/
      FOOTER = /\A\/(?<count>\d+)\z/
      INTEGER = /\A-?\d+\z/

      def self.parse(text)
        lines = text.to_s.each_line(chomp: true).to_a
        header = HEADER.match(lines.first.to_s)
        raise ArgumentError, "not an xdump header: #{lines.first.inspect}" unless header

        footer = FOOTER.match(lines.last.to_s)
        raise ArgumentError, "not an xdump footer: #{lines.last.inspect}" unless footer

        records = lines[1..-2].map { |line| parse_record(line) }
        count = footer[:count].to_i
        if records.size != count
          raise ArgumentError, "xdump #{header[:table]}: footer says #{count} records, got #{records.size}"
        end

        Dump.new(table: header[:table], timestamp: header[:timestamp].to_i, records: records)
      end

      def self.parse_record(line)
        line.split(" ").map { |token| parse_field(token) }
      end
      private_class_method :parse_record

      # A quoted string never contains a literal space — the wire form
      # escapes it as \040 — so splitting a record on plain spaces is enough
      # to tokenize it; no quote-aware scanner is needed.
      def self.parse_field(token)
        return nil if token == "nil"
        return unescape(token[1..-2]) if token.start_with?('"') && token.end_with?('"')
        return token.to_i if INTEGER.match?(token)

        Float(token)
      end
      private_class_method :parse_field

      def self.unescape(string)
        string.gsub(/\\(\d{3})/) { $1.to_i(8).chr }
      end
      private_class_method :unescape
    end
  end
end
