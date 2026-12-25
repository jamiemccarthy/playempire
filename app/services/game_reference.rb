# Recognises game-reference tags in a forum post (D-42).
#
# A reference is a single inline token a poster writes that the renderer
# resolves to an embed of a piece of a finished game. The grammar:
#
#   [[game:NAME|KIND:TARGET|OPTION|OPTION]]
#
# KIND:TARGET is one of:
#   sector:X,Y         a window of the world map centred on sector (X,Y)
#   unit:TYPE:UID      one unit (TYPE in ship/plane/land/nuke) by its uid
#   command:NAT:SEQ    one command by country name and its per-country sequence
#
# Each option may be left out, and they go in either order:
#   turn:N             the turn to show; the game's last captured one if left out
#   turn:N..M          a sector only: animated over those turns
#   size:N             a sector only: how many rows the window has above and below
#                      its center, one of WorldPicture::SIZES
#
# X and Y have at most four digits and may be negative; every other number has
# at most six. That keeps them all within what the database can look up. NAT is
# a country name: letters and digits with single spaces between words
# (NameFormat). A tag that does not fit exactly is not a reference: it is not
# returned, and the caller leaves it as the poster's literal text.
#
# A reference that cannot be resolved — unknown game, one that isn't finished, no
# snapshot, a sector the world doesn't have — resolves to nil and the caller
# keeps the token as literal text, never an error.
module GameReference
  Ref = Struct.new(
    :raw, :kind, :game_name, :x, :y, :size, :unit_type, :uid, :country_name, :sequence,
    :turn, :turn_to,
    keyword_init: true
  )

  TOKEN = %r{\[\[game:(?<game>[A-Za-z0-9_-]+)\|
              (?:(?<kind>sector):(?<x>-?\d{1,4}),(?<y>-?\d{1,4})
               | (?<kind>unit):(?<unit_type>ship|plane|land|nuke):(?<uid>\d{1,6})
               | (?<kind>command):(?<country>[A-Za-z][A-Za-z0-9]*(?:[ ][A-Za-z0-9]+)*):(?<sequence>\d{1,6}))
              (?<options>(?:\|(?:turn|size):[\d.]+)*)\]\]}x
  TURNS = /\A(\d{1,6})(?:\.\.(\d{1,6}))?\z/

  # All references in `text`, in order of appearance. A token that is not a
  # well-formed reference is simply not returned; the caller leaves it as text.
  def self.extract(text)
    refs = []
    text.to_s.scan(TOKEN) { refs << build(Regexp.last_match) }
    refs.compact
  end

  def self.build(match)
    options = options_from(match[:options], sector: match[:kind] == "sector")
    return if options.nil?

    Ref.new(raw: match[0].dup, kind: match[:kind], game_name: match[:game],
            x: match[:x]&.to_i, y: match[:y]&.to_i,
            unit_type: match[:unit_type], uid: match[:uid]&.to_i,
            country_name: match[:country], sequence: match[:sequence]&.to_i, **options)
  end
  private_class_method :build

  # The size and turns that "|size:3|turn:5..20" asks for, or nil when it isn't
  # something this kind of reference can have.
  def self.options_from(text, sector:)
    pairs = text.split("|").compact_blank.map { |option| option.split(":") }
    given = pairs.to_h
    return if given.size < pairs.size

    turns = TURNS.match(given["turn"]) if given["turn"]
    return if given["turn"] && (turns.nil? || (turns[2] && !sector))

    size = WorldPicture::SIZES.find { |rows| rows.to_s == given["size"] }
    return if given["size"] && (size.nil? || !sector)

    size ||= WorldPicture::USUAL_SIZE if sector
    { size: size, turn: turns && turns[1].to_i, turn_to: turns && turns[2]&.to_i }
  end
  private_class_method :options_from
end
