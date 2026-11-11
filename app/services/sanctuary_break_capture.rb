# Notices when the server confirms a country left sanctuary, and stamps it.
#
# Called from EmpireOutputBroadcast.deliver, the same point ScrollbackCapture
# hooks into. This never runs `break` itself — that stays the player's own
# command — it only records that the server already answered it. The line
# matched is bsanct()'s own ("%s is no longer a sanctuary.\n",
# empserver-docker src/lib/subs/bsanct.c), the same "match the server's own
# prose" approach CountryClaim::USAGE_LINE and SectorMapView already use.
class SanctuaryBreakCapture
  CONFIRMATION = / is no longer a sanctuary\.\z/

  # The country, when this output is what stamped it; otherwise nil.
  def self.observe(game:, country:, payload:)
    return unless payload[:kind].to_s == "batch"
    return unless Array(payload[:lines]).any? { |line| confirms_break?(line) }

    record = Country.joins(:game).find_by(games: { name: game }, name: country)
    return if record.nil? || record.broke_sanctuary?

    record.update!(broke_sanctuary_at: Time.current)
    record
  end

  def self.confirms_break?(line)
    Array(line[:runs]).map { |run| run[:text].to_s }.join.match?(CONFIRMATION)
  end
  private_class_method :confirms_break?
end
