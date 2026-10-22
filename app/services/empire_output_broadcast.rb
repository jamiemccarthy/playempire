# Sends one chunk of Empire output to whoever has that country's page open.
#
# The gateway has already decided what a chunk is: everything one command
# produced, or a single asynchronous message. This turns it into Turbo Stream
# actions and nothing more — no parsing, no interpretation of what the command
# did.
class EmpireOutputBroadcast
  # Everything the gateway sends, plus the player's own input, which Empire
  # never sends back: "echo" for a command line, "answer" for the answer to a
  # question a running command asked (with that question, so the transcript
  # can show the two on one line, as a terminal would). The transcript holds
  # only those and Empire's own text (D-61). "refused" is the app's or
  # gateway's own refusal of a command: it goes to the status line beside the
  # command field, never to the transcript or the scrollback.
  KINDS = %w[batch flash inform exit refused echo answer].freeze

  CLOCK = "game-clock".freeze
  WARNINGS = "warnings-pane".freeze
  CHECKLIST = "checklist-pane".freeze
  COMMAND_STATUS = "command-status".freeze
  # Where a new-message alert is appended: an element outside the transcript
  # that tab_alerts_controller.js watches.
  ALERT_FEED = "tab-alert-feed".freeze

  TRANSCRIPT = "empire-transcript".freeze
  PROMPT = "empire-prompt".freeze
  # The last line of the transcript while a question is waiting: the question,
  # marked as open. Broadcast only, never saved to the scrollback — the saved
  # form is the "answer" line that replaces it.
  OPEN_QUESTION = "empire-open-question".freeze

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

  def self.answer(game:, country:, question:, line:)
    deliver(game: game, country: country, payload: { kind: "answer", question: question, text: line })
  end

  # Replaces the status line beside the command field with a refusal.
  def self.refusal(game:, country:, text:)
    deliver(game: game, country: country, payload: { kind: "refused", text: text })
  end

  # Tells the country's open page that something needs attention, without
  # writing anything into the transcript.
  def self.alert(game:, country:, kind:)
    Turbo::StreamsChannel.broadcast_append_to(
      stream_name(game: game, country: country),
      target: ALERT_FEED,
      partial: "empire/outputs/alert",
      locals: { kind: kind }
    )
  end

  # Swaps the sidebar game clock for a freshly rendered one on the country's page.
  def self.clock(game:, country:)
    record = Game.find_by(name: game)
    return unless record

    Turbo::StreamsChannel.broadcast_replace_to(
      stream_name(game: game, country: country),
      target: CLOCK,
      partial: "plays/clock",
      locals: { game: record }
    )
  end

  # Swaps the warnings pane for a freshly rendered one on the country's page.
  def self.warnings(game:, country:)
    record = Country.joins(:game).find_by(games: { name: game }, name: country)
    return unless record

    Turbo::StreamsChannel.broadcast_replace_to(
      stream_name(game: game, country: country),
      target: WARNINGS,
      partial: "plays/warnings",
      locals: { country: record }
    )
  end

  # Swaps the first-session checklist for a freshly rendered one (R-104).
  def self.checklist(game:, country:)
    record = Country.joins(:game).find_by(games: { name: game }, name: country)
    return unless record

    Turbo::StreamsChannel.broadcast_replace_to(
      stream_name(game: game, country: country),
      target: CHECKLIST,
      partial: "plays/checklist",
      locals: { country: record }
    )
  end

  def self.deliver(game:, country:, payload:)
    kind = payload[:kind].to_s
    return false unless KINDS.include?(kind)

    # An inform is the async "you have new mail" poke the server raises when a
    # telegram lands — a declaration of war included. A player who muted
    # notifications gets the substance but not the poke, so neither the
    # open page nor the scrollback is touched. App-message informs are already
    # withheld upstream in MessageBroadcast, so this is the gateway's own
    # C_INFORM notice.
    return true if kind == "inform" && muted_recipient?(game: game, country: country)

    stream = stream_name(game: game, country: country)

    if kind == "refused"
      broadcast_command_status(stream, payload[:text])
      return true
    end

    ScrollbackCapture.append(game: game, country: country, payload: payload)
    SanctuaryBreakCapture.observe(game: game, country: country, payload: payload)

    # An answer closes the open question; so does any new prompt, including
    # the command prompt that ends a command nobody answered.
    Turbo::StreamsChannel.broadcast_remove_to(stream, target: OPEN_QUESTION) if closes_question?(payload)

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
    broadcast_open_question(stream, payload[:prompt]) if payload.dig(:prompt, :type).to_s == "argument"

    true
  end

  def self.broadcast_command_status(stream, text)
    Turbo::StreamsChannel.broadcast_replace_to(
      stream,
      target: COMMAND_STATUS,
      partial: "empire/outputs/command_status",
      locals: { text: text }
    )
  end
  private_class_method :broadcast_command_status

  def self.closes_question?(payload)
    payload[:kind].to_s == "answer" || payload[:prompt].present?
  end
  private_class_method :closes_question?

  def self.broadcast_open_question(stream, prompt)
    return if prompt[:text].blank?

    Turbo::StreamsChannel.broadcast_append_to(
      stream,
      target: TRANSCRIPT,
      partial: "empire/outputs/open_question",
      locals: { question: prompt[:text] }
    )
  end
  private_class_method :broadcast_open_question

  def self.broadcast_prompt(stream, game_name, prompt)
    Turbo::StreamsChannel.broadcast_replace_to(
      stream,
      target: PROMPT,
      partial: "empire/outputs/prompt",
      locals: { prompt: prompt, game: Game.find_by(name: game_name) }
    )
  end
  private_class_method :broadcast_prompt

  # Whether the country's player has muted notifications. Resolved only for the
  # rare async kinds that need it, never per command output.
  def self.muted_recipient?(game:, country:)
    Country.joins(:game).find_by(games: { name: game }, name: country)&.user&.mute_notifications?
  end
  private_class_method :muted_recipient?
end
