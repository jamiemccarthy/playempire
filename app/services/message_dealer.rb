# Sends a message to the countries it is addressed to, capturing the recipient
# list at send time.
#
# The three kinds differ only in how the audience is chosen — direct is handed
# its countries, announce is every country in the game, wall is the sender's
# allies as Empire currently believes them (see RelationsRead; the read is
# injected so specs do not need a live Empire). Whatever the audience, one
# Message and one MessageDelivery per recipient are created together, so a
# message "reaches exactly the countries it should" and that set is frozen the
# moment it is sent.
#
# The Message also keeps the names a direct message was addressed to, for the
# sender's Sent list, whoever it actually reached.
#
# Returns the Message, or nil when there is nobody to send to. The Empire read
# for an allies broadcast failing (gateway down) yields no recipients, so a wall
# collapses to nothing rather than going home correct — the sender is not told
# it reached allies it did not actually have.
class MessageDealer
  # Reads the sender's allies live from Empire at send time.
  EMPIRE_ALLIES = lambda { |game, sender|
    RelationsRead.allies(game: game, sender: sender)
  }.freeze

  def self.deliver(game:, sender:, kind:, body:, to: nil, allies: EMPIRE_ALLIES)
    new(game:, sender:, kind:, body:, to:, allies:).deliver
  end

  def initialize(game:, sender:, kind:, body:, to:, allies:)
    @game = game
    @sender = sender
    @kind = kind
    @body = body
    @to = to
    @allies = allies
  end

  def deliver
    recipients = reject_blocked(audience)
    return nil if recipients.empty?

    ActiveRecord::Base.transaction do
      message = Message.create!(game: @game, sender: @sender, kind: @kind, body: @body,
                                addressed_to: addressed_names)
      recipients.each { |country| message.deliveries.create!(recipient: country) }
      message
    end
  end

  private

  # Who a direct message was addressed to, kept for the sender's Sent list.
  # It names everyone the sender chose, blocked or not, so the list never shows
  # who was dropped (D-41). Announcements and allied messages have no names.
  def addressed_names
    @kind.to_sym == :direct ? @to.map(&:name) : []
  end

  # A block is mutual, so one in either direction keeps the pair's mail apart:
  # among the countries a message was addressed to, drop any whose player has
  # blocked the sender or been blocked by them. The sender is not told, which
  # is the point — the message simply goes to whoever is left.
  def reject_blocked(countries)
    sender_user = @sender.user
    return countries if sender_user.nil?

    countries.reject { |country| country.user && sender_user.blocked_with?(country.user) }
  end

  def audience
    case @kind.to_sym
    when :direct
      raise ArgumentError, "direct message needs to: recipients" if @to.to_a.empty?

      @to
    when :announce
      @game.countries.to_a
    when :wall
      Array(@allies.call(@game, @sender))
    else
      raise ArgumentError, "unknown message kind #{@kind.inspect}"
    end
  end
end
