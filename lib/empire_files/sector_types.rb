# frozen_string_literal: true

module EmpireFiles
  # The sector types: the number a snapshot's `des` holds, the character maps
  # show for it, and its name. Read from the first table in Empire's
  # sect.config, which has one line per type.
  module SectorTypes
    LINE = /\A\s*(?<number>\d+)\s+"(?<glyph>\\\d{3}|[^"\\])"\s.*"(?<name>[^"]+)"\s*\z/

    def self.from(sect_config)
      table = sect_config.lines.map(&:strip).take_while { |line| line != "/config" }
      types = table.filter_map { |line| LINE.match(line) }.map do |type|
        { number: type[:number].to_i, glyph: character(type[:glyph]), name: type[:name] }
      end
      unless types.any? && types.map { |type| type[:number] } == (0...types.size).to_a
        raise Error, "expected sector types numbered from 0 in sect.config, found #{types.map { |type| type[:number] }}"
      end

      types
    end

    # A backslash is written as its octal code, "\134".
    def self.character(written)
      written.start_with?("\\") ? written.delete_prefix("\\").oct.chr : written
    end
    private_class_method :character
  end
end
