# Recognises game-reference tags in a forum post (D-42).
#
# A reference is a single inline token a poster writes that the renderer
# resolves to an embed of a piece of a finished game. The grammar:
#
#   [[game:NAME|KIND:TARGET[@TURN]]]
#
# KIND:TARGET is one of:
#   sector:X,Y         a window of the world map centred on sector (X,Y);
#                      with @FROM..TO, animated over those turns
#   unit:TYPE:UID      one unit (TYPE in ship/plane/land/nuke) by its uid
#   command:NAT:SEQ    one command by country name and its per-country sequence
#
# X and Y have at most four digits and may be negative; every other number has
# at most six. That keeps them all within what the database can look up. NAT is a country
# name: letters and digits with single spaces between words (NameFormat). A tag that does not fit exactly is not a reference: it is
# not returned, and the caller leaves it as the poster's literal text.
#
# TURN is optional and defaults, when resolving, to the game's last captured
# turn. A reference that cannot be resolved — unknown game, no snapshot, a
# sector far from any captured state — resolves to nil and the caller keeps the
# token as literal text, never an error.
module GameReference
  Ref = Struct.new(
    :raw, :kind, :game_name, :x, :y, :unit_type, :uid, :country_name, :sequence,
    :turn, :turn_to,
    keyword_init: true
  )

  # Each kind has its own TARGET pattern; `kind` and `arg` name whichever
  # alternative matched.
  TOKEN = %r{\[\[game:(?<game>[A-Za-z0-9_-]+)\|
              (?:(?<kind>sector):(?<arg>-?\d{1,4},-?\d{1,4})(?:@(?<turn>\d{1,6})(?:\.\.(?<turn_to>\d{1,6}))?)?
               | (?:(?<kind>unit):(?<arg>(?:ship|plane|land|nuke):\d{1,6})
                  | (?<kind>command):(?<arg>[A-Za-z][A-Za-z0-9]*(?:[ ][A-Za-z0-9]+)*:\d{1,6}))
                 (?:@(?<turn>\d{1,6}))?)\]\]}x

  # All references in `text`, in order of appearance. A token that is not a
  # well-formed reference is simply not returned; the caller leaves it as text.
  def self.extract(text)
    refs = []
    text.to_s.scan(TOKEN) { refs << build(Regexp.last_match) }
    refs
  end

  def self.build(match)
    arg = match[:arg].to_s
    attrs = {
      raw: match[0].dup, kind: match[:kind], game_name: match[:game],
      turn: match[:turn]&.to_i, turn_to: match[:turn_to]&.to_i
    }

    case match[:kind]
    when "sector"
      x, y = arg.split(",").map(&:to_i)
      attrs.merge!(x: x, y: y)
    when "unit"
      kind, uid = arg.split(":")
      attrs.merge!(unit_type: kind, uid: uid.to_i)
    when "command"
      name, seq = arg.split(":")
      attrs.merge!(country_name: name, sequence: seq.to_i)
    end

    Ref.new(**attrs)
  end
  private_class_method :build
end
