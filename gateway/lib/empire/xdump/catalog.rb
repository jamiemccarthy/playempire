require_relative "parser"

module Empire
  module Xdump
    # What `xdump meta <table>` and its own bootstrap describe: the table
    # names and IDs in this session's world, and the field layout of each
    # table asked about. Everything here is fetched from the live server and
    # cached for the life of the Catalog — table IDs are only stable for one
    # running server, never hard-coded (`doc/xdump`: "clients hard-code
    # names... the numbers... are none of the client's business").
    #
    # A Catalog is handed a block that turns one `xdump` command line into
    # the raw text response — see Empire::Xdump.raw_text for the adapter that
    # gets that text out of a live Session#run batch.
    class Catalog
      FieldDescriptor = Struct.new(:name, :type, :flags, :len, :table_id, :table_name, keyword_init: true) do
        def array? = len.positive?
        def bits? = flags.include?("bits")
        def deity_only? = flags.include?("deity")
        def hidden? = flags.include?("hidden")
      end

      def initialize(&runner)
        @runner = runner
        @tables = nil
        @type_symbols = nil
        @flag_symbols = nil
        @meta = {}
        @symbols = {}
      end

      # Table ID => table name, for this session's server. Needed to turn a
      # field's numeric table reference (from its meta record) into a name
      # Catalog's other methods can act on.
      def tables
        @tables ||= dump("xdump table *").records.to_h { |id, name| [ id, name ] }
      end

      # The field layout of one table: name, decoded type ("d"/"g"/"s"),
      # decoded flags, array length (0 for a scalar field), and — when the
      # field references another table — that table's ID and name.
      def meta(table_name)
        @meta[table_name] ||= dump("xdump meta #{table_name}").records.map { |record|
          name, type_value, flags_value, len, table_value = record
          referenced = table_value == -1 ? nil : table_value

          FieldDescriptor.new(
            name: name,
            type: type_symbols.fetch(type_value),
            flags: decode_flag_bits(flags_value),
            len: len,
            table_id: referenced,
            table_name: referenced && tables[referenced]
          )
        }
      end

      # A "symbol table" is `doc/xdump`'s term for a plain value-name lookup
      # table (nation-status, plane-flags, and so on) — the leftmost column
      # is the value, the next is its name. Anything else a field's `table`
      # entry could reference (sect-chr, nat, ship) is a foreign key into a
      # richer table, not a symbol to resolve here.
      def symbol_table?(table_name)
        fields = meta(table_name)
        fields.size == 2 && fields[0].type == "d" && fields[1].type == "s"
      end

      # Value => name for a symbol table, fetched and cached on first use.
      def symbols(table_name)
        @symbols[table_name] ||= dump("xdump #{table_name} *").records.to_h { |value, name| [ value, name ] }
      end

      private

      # Field metadata encodes each field's type ("d"/"g"/"s") and flags
      # ("deity"/"bits"/"hidden") as integers too, decoded via the same
      # mechanism as everything else. `xdump meta meta` names which tables
      # they come from; this is the one place that bootstraps by field
      # position rather than by looking a table up in `tables`, because nothing
      # is known yet.
      def bootstrap_symbol_table_id(field_name)
        record = dump("xdump meta meta").records.find { |fields| fields[0] == field_name }
        record[4]
      end

      def type_symbols
        @type_symbols ||= dump("xdump #{bootstrap_symbol_table_id('type')} *").records.to_h { |v, n| [ v, n ] }
      end

      def flag_symbols
        @flag_symbols ||= dump("xdump #{bootstrap_symbol_table_id('flags')} *").records.to_h { |v, n| [ v, n ] }
      end

      def decode_flag_bits(bits)
        flag_symbols.filter_map { |bit, name| name if bits & bit != 0 }
      end

      def dump(command)
        Parser.parse(@runner.call(command))
      end
    end
  end
end
