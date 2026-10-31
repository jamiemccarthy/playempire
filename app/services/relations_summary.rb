# Turns the relations table a player's `xdump relat` returns (records of
# `uid` and `relations`, the latter indexed by country number) into one row per
# other country: the stance this country holds toward it, and the stance it
# holds back. Empire's own masking leaves "unknown" (or nothing) where this
# country has no contact; that is kept as "unknown", never filled in.
class RelationsSummary
  Row = Struct.new(:name, :ours, :theirs, keyword_init: true)

  def self.for(country:, records:)
    names = country.game.countries.pluck(:number, :name).to_h
    by_uid = records.index_by { |record| record["uid"] }
    own = by_uid.dig(country.number, "relations") || []

    names.except(country.number).sort.map do |number, name|
      theirs = by_uid.dig(number, "relations") || []
      Row.new(name: name, ours: stance(own[number]), theirs: stance(theirs[country.number]))
    end
  end

  # Empire's names for relations are single words except "at-war", which
  # reads as two.
  def self.stance(value)
    value.presence&.tr("-", " ") || "unknown"
  end
  private_class_method :stance
end
