require_relative "xdump/parser"
require_relative "xdump/catalog"
require_relative "xdump/decoder"

module Empire
  # Decodes `xdump`'s self-describing table dumps into structured Ruby data —
  # see `doc/xdump` in the empserver tree and `PLAN.md` §2.5/§2.6. Parser
  # reads the wire grammar, Catalog fetches and caches a table's field
  # layout (and the symbol tables its fields reference), Decoder combines the
  # two into name-keyed records.
  #
  # Nothing here touches a socket. A Catalog is handed a block that returns
  # the raw text of one `xdump` command; #raw_text is the adapter that gets
  # that text out of a live Session#run batch, whose lines already arrived
  # decoded into highlight runs rather than plain text.
  module Xdump
    def self.raw_text(batch)
      batch[:lines].map { |line| line[:runs].map { |run| run[:text] }.join }.join("\n")
    end
  end
end
