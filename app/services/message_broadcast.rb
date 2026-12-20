# After a message is stored and its deliveries committed, pushes it to each
# recipient's open play page so it arrives without a refresh.
#
# Two things travel on the recipient's existing per-country stream: an alert
# for the tab-title count and browser notification (kept out of the transcript,
# D-61), and the unread count in the play sidebar, replaced to the number that
# includes this message. With no page open the Turbo broadcasts are no-ops.
#
# The sender is skipped, so the author of an announce does not get told "a new
# announcement" by their own broadcast. A recipient who has paused alerts
# gets no alert, only the new unread count; the message still lands in the
# inbox.
class MessageBroadcast
  UNREAD_COUNT = "messages-unread-count".freeze

  def self.deliver(message)
    message.deliveries.includes(:recipient).each do |delivery|
      recipient = delivery.recipient
      next if recipient == message.sender

      notify(recipient, message)
    end
  end

  def self.notify(recipient, message)
    stream = EmpireOutputBroadcast.stream_name(
      game: message.game.name, country: recipient.gateway_name
    )

    unless recipient.user&.pause_alerts?
      EmpireOutputBroadcast.alert(game: message.game.name, country: recipient.gateway_name, kind: "message")
    end

    Turbo::StreamsChannel.broadcast_replace_to(
      stream,
      target: UNREAD_COUNT,
      partial: "messages/unread_count",
      locals: { count: recipient.received_deliveries.unread.count }
    )
  end
  private_class_method :notify
end
