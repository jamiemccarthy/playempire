# Sends one chunk of Empire output to whoever has that country's page open.
#
# The gateway has already decided what a chunk is: everything one command
# produced, or a single asynchronous message. This turns it into Turbo Stream
# actions and nothing more — no parsing, no interpretation of what the command
# did.
class EmpireOutputBroadcast
  # Everything the gateway sends, plus "echo" — the player's own command line,
  # which Empire never sends back, so the transcript would otherwise show
  # answers with no questions.
  KINDS = %w[batch flash inform exit refused echo].freeze

  TRANSCRIPT = "empire-transcript".freeze
  PROMPT = "empire-prompt".freeze

  # Where the play page listens, and what turbo-rails broadcasts on.
  #
  # Keyed by country rather than by session so that a page left open survives
  # the gateway restarting and opening a new session underneath it. A single
  # string rather than an array of streamables, so the name the page subscribes
  # to and the name Action Cable sees are the same thing.
  def self.stream_name(game:, country:) = "empire:#{game}:#{country}"

  def self.echo(game:, country:, line:)
    deliver(game: game, country: country, payload: { kind: "echo", text: line })
  end

  def self.deliver(game:, country:, payload:)
    kind = payload[:kind].to_s
    return false unless KINDS.include?(kind)

    ScrollbackCapture.append(game: game, country: country, payload: payload)
    SanctuaryBreakCapture.observe(game: game, country: country, payload: payload)

    stream = stream_name(game: game, country: country)

    Turbo::StreamsChannel.broadcast_append_to(
      stream,
      target: TRANSCRIPT,
      partial: "empire/outputs/output",
      locals: { payload: payload }
    )

    # A batch ends at a prompt, and the prompt is what the input needs to know:
    # whether the server wants a command or the answer to a question, and how
    # many BTUs are left to spend.
    broadcast_prompt(stream, game, payload[:prompt]) if payload[:prompt].present?

    true
  end

  def self.broadcast_prompt(stream, game_name, prompt)
    Turbo::StreamsChannel.broadcast_replace_to(
      stream,
      target: PROMPT,
      partial: "empire/outputs/prompt",
      locals: { prompt: prompt, game: Game.find_by(name: game_name) }
    )
  end
  private_class_method :broadcast_prompt
end
