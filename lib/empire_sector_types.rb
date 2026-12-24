# frozen_string_literal: true

require "json"

# What each number in a world snapshot's `des` field stands for: the character
# Empire's maps show for that sector type, and the type's name.
#
# The list comes from Empire's own source, so it is generated and not kept in
# this repository (EmpireFiles, D-2).
module EmpireSectorTypes
  PATH = File.expand_path("../config/empire/sector_types.json", __dir__)
  UNKNOWN_GLYPH = "?"

  unless File.exist?(PATH)
    raise LoadError, "#{PATH} is missing. Run `bin/rails empire_files:generate` to make it."
  end

  GLYPHS, NAMES = JSON.parse(File.read(PATH)).fetch("sector_types").then do |types|
    [ types.to_h { |type| type.values_at("number", "glyph") }.freeze,
      types.to_h { |type| type.values_at("glyph", "name") }.freeze ]
  end

  def self.glyph(number) = GLYPHS.fetch(number, UNKNOWN_GLYPH)
end
