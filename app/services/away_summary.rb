# What a returning player missed: the updates that ran, and the messages that
# arrived, since the page was last open for their country (R-102).
#
# Built from the country's `last_seen_turn` and `last_seen_at` as they stood
# before this page load records the visit. Nil when nothing was missed — a
# first visit, a game with no turn yet, or a page left open through every
# update (the page keeps the two columns current while it is open; see
# SeenController).
class AwaySummary
  attr_reader :missed, :first_turn, :last_turn, :since

  def self.for(country:, game:)
    seen_turn = country.last_seen_turn
    seen_at = country.last_seen_at
    return nil if seen_turn.nil? || seen_at.nil? || game.turn.nil? || game.turn <= seen_turn

    new(country: country, since: seen_at, first_turn: seen_turn + 1, last_turn: game.turn)
  end

  def initialize(country:, since:, first_turn:, last_turn:)
    @country = country
    @since = since
    @first_turn = first_turn
    @last_turn = last_turn
    @missed = last_turn - first_turn + 1
  end

  # Messages from other countries delivered after `since`. Read or not: the
  # player was away when they arrived.
  def message_count
    @message_count ||= @country.received_deliveries
      .joins(:message)
      .where(created_at: since..)
      .where.not(messages: { sender_id: @country.id })
      .count
  end
end
