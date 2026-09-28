# After a message is stored and its deliveries committed, pushes it to each
# recipient's open play page so it arrives without a refresh (AD4).
#
# Two things travel on the recipient's existing per-country stream: a line in
# the transcript — Empire's C_INFORM "you have mail" signal, now a Rails-side
# notice — and the unread count in the play sidebar, replaced to the number
# that includes this message. Neither needs a page open to be safe: with no
# subscriber the Turbo broadcasts are no-ops, and the transcript line still
# lands in that country's Scrollback so it survives a later reload.
#
# The sender is skipped, so the author of an announce does not get told "a new
# announcement" by their own broadcast. A recipient who has muted notifications
# is skipped too — their message still lands in the inbox, it just does not
# interrupt an open play page (AD5).
class MessageBroadcast
  def self.deliver(message)
    message.deliveries.includes(:recipient).each do |delivery|
      recipient = delivery.recipient
      next if recipient == message.sender
      next if recipient.user&.mute_notifications?

      notify(recipient, message)
    end
  end

  def self.notify(recipient, message)
    stream = EmpireOutputBroadcast.stream_name(
      game: message.game.name, country: recipient.gateway_name
    )

    EmpireOutputBroadcast.deliver(
      game: message.game.name,
      country: recipient.gateway_name,
      payload: { kind: "inform", text: arrival_text(message) }
    )

    Turbo::StreamsChannel.broadcast_replace_to(
      stream,
      target: "messages-unread-count",
      partial: "messages/unread_count",
      locals: { count: recipient.received_deliveries.unread.count }
    )
  end
  private_class_method :notify

  # What the transcript says when a message lands. Named rather than generic —
  # "New allied message from Freedonia" tells the player why a line arrived
  # mid-command. The body lives on the messages page.
  def self.arrival_text(message)
    sender = message.sender&.name
    case message.kind.to_sym
    when :announce then "New announcement#{from(sender)}"
    when :wall then "New allied message#{from(sender)}"
    else "New message#{from(sender)}"
    end
  end
  private_class_method :arrival_text

  def self.from(sender) = sender ? " from #{sender}" : ""
  private_class_method :from
end
