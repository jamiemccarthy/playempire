# Appends one output payload to the country's Scrollback, as plain text.
# Called from EmpireOutputBroadcast.deliver, the single point every line of
# output passes through — the player's own commands (echoed) and the
# server's replies alike.
#
# Mirrors EmpireHelper#empire_output's cases, minus the HTML: this is what a
# real telnet client would have printed, not what the transcript renders.
#
# Returns the positions the text was saved at (Scrollback.append!), or nil when
# nothing was saved.
class ScrollbackCapture
  def self.append(game:, country:, payload:)
    record = Country.joins(:game).find_by(games: { name: game }, name: country)
    return unless record

    text = plain_text(payload)
    return if text.blank?

    Scrollback.append!(country: record, text: "#{text}\n")
  end

  def self.plain_text(payload)
    case payload[:kind].to_s
    when "batch"
      Array(payload[:lines]).map { |line| plain_runs(line[:runs]) }.join("\n")
    when "echo"
      "> #{payload[:text]}"
    when "answer"
      "#{payload[:question].to_s.rstrip} #{payload[:text]}"
    else
      (payload[:text].presence || payload[:detail]).to_s
    end
  end

  def self.plain_runs(runs) = Array(runs).map { |run| run[:text].to_s }.join

  private_class_method :plain_text, :plain_runs
end
