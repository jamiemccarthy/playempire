# Sends one chunk of Empire output to whoever has that session's page open.
#
# The gateway has already decided what a chunk is: everything one command
# produced, or a single asynchronous message. This turns it into a Turbo Stream
# append and nothing more — no parsing, no interpretation of what the command
# did.
class EmpireOutputBroadcast
  KINDS = %w[batch flash inform exit refused].freeze

  # Where the play page listens, and what turbo-rails broadcasts on. Keyed by
  # session rather than by country so two games for the same player cannot
  # cross. A single string rather than an array of streamables, so the name the
  # page subscribes to and the name Action Cable sees are the same thing.
  def self.stream_name(session_id) = "empire_session:#{session_id}"

  def self.deliver(game:, session_id:, payload:)
    kind = payload[:kind].to_s
    return false unless KINDS.include?(kind)

    Turbo::StreamsChannel.broadcast_append_to(
      stream_name(session_id),
      target: "empire-transcript",
      partial: "empire/outputs/output",
      locals: { payload: payload, game: game, session_id: session_id }
    )
    true
  end
end
