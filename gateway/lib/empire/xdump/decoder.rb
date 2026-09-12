require_relative "catalog"

module Empire
  module Xdump
    # Turns a Parser::Dump's raw field arrays into an array of name-keyed
    # hashes, using a Catalog for the meaning of each column: a string or
    # number kept as-is, a bitset decoded to the names of the bits that are
    # set, a symbol-table reference decoded to its name, and a foreign key
    # into anything else left as the raw integer for the caller to chase.
    #
    # `-1` is the documented null key for any non-bitset table reference and
    # decodes to nil, whether or not the referenced table turns out to be a
    # resolvable symbol table.
    class Decoder
      def initialize(catalog)
        @catalog = catalog
      end

      def decode(table_name, dump)
        fields = @catalog.meta(table_name)
        return [] if dump.records.empty?

        present = fields_present_in(fields, dump.records.first.size)
        dump.records.map { |record| decode_record(present, record) }
          .each { |record| record.delete(:passwd) }
      end

      private

      # A non-deity's dump silently drops every deity-only field from each
      # record rather than sending it as null — the record is shorter, not
      # sparser. Detect which shape this dump is by comparing the first
      # record's length against the two possible totals, once per dump.
      def fields_present_in(fields, record_length)
        full = fields.sum { |field| field.array? ? field.len : 1 }
        return fields if record_length == full

        visible = fields.reject(&:deity_only?)
        player_length = visible.sum { |field| field.array? ? field.len : 1 }
        return visible if record_length == player_length

        raise ArgumentError,
          "xdump record has #{record_length} fields; expected #{full} (deity) or #{player_length} (player)"
      end

      def decode_record(fields, record)
        cursor = record.each
        fields.to_h { |field|
          raw = field.array? ? Array.new(field.len) { cursor.next } : cursor.next
          [ field.name.to_sym, decode_value(field, raw) ]
        }
      end

      def decode_value(field, raw)
        return raw.map { |value| decode_scalar(field, value) } if field.array?

        decode_scalar(field, raw)
      end

      def decode_scalar(field, value)
        case field.type
        when "s" then value
        when "g" then value&.to_f
        when "d" then decode_int(field, value)
        else value
        end
      end

      def decode_int(field, value)
        return value if field.table_name.nil?
        return decode_bits(field, value) if field.bits?
        return nil if value == -1

        @catalog.symbol_table?(field.table_name) ? @catalog.symbols(field.table_name).fetch(value, value) : value
      end

      def decode_bits(field, value)
        @catalog.symbols(field.table_name).filter_map { |bit, name| name if value & bit != 0 }
      end
    end
  end
end
