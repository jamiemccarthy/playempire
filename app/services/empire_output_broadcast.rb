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
  BUDGET = "budget-pane".freeze
  CHECKLIST = "checklist-pane".freeze
  COMMAND_STATUS = "command-status".freeze
  # Whether the country is in sanctuary, for the browser's command help.
  STANDING = "command-help-standing".freeze
  # Where a new-message alert is appended: an element outside the transcript
  # that tab_alerts_controller.js watches.
  ALERT_FEED = "tab-alert-feed".freeze

  TRANSCRIPT = "empire-transcript".freeze
  PROMPT = "empire-prompt".freeze
  BTUS = "command-btus".freeze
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

  # Swaps the warnings pane (starvation, R-100) for a freshly rendered one on
  # the country's page.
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

  # Swaps the budget pane for a freshly rendered one (R-121).
  def self.budget(game:, country:)
    record = Country.joins(:game).find_by(games: { name: game }, name: country)
    return unless record

    Turbo::StreamsChannel.broadcast_replace_to(
      stream_name(game: game, country: country),
      target: BUDGET,
      partial: "plays/budget",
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

    stream = stream_name(game: game, country: country)

    if kind == "refused"
      broadcast_command_status(stream, payload[:text])
      return true
    end

    saved_at = ScrollbackCapture.append(game: game, country: country, payload: payload)
    broke = SanctuaryBreakCapture.observe(game: game, country: country, payload: payload)
    broadcast_standing(stream, broke) if broke

    # An answer closes the open question; so does any new prompt, including
    # the command prompt that ends a command nobody answered.
    Turbo::StreamsChannel.broadcast_remove_to(stream, target: OPEN_QUESTION) if closes_question?(payload)

    # A batch ends at a prompt, and the prompt is what the input needs to know:
    # whether the server wants a command or the answer to a question, and how
    # many BTUs are left to spend. It goes before the output, because new
    # output makes the play page reload its panes, and a page that already
    # knows a question is open holds those reads, which would only be refused.
    broadcast_prompt(stream, payload[:prompt]) if payload[:prompt].present?

    Turbo::StreamsChannel.broadcast_append_to(
      stream,
      target: TRANSCRIPT,
      partial: "empire/outputs/output",
      # Empire's flash and inform lines always reach the transcript (D-61); a
      # player who paused alerts gets them unmarked, so they raise no tab-title
      # count or browser notification.
      locals: { payload: payload, alert: !alerts_paused?(game: game, country: country), saved_at: saved_at }
    )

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

  # The command help and Tab completion in the browser widen to an active
  # country's commands without a reload.
  def self.broadcast_standing(stream, country)
    Turbo::StreamsChannel.broadcast_replace_to(
      stream, target: STANDING, partial: "plays/command_help_standing", locals: { country: country }
    )
  end
  private_class_method :broadcast_standing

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

  def self.broadcast_prompt(stream, prompt)
    Turbo::StreamsChannel.broadcast_replace_to(
      stream, target: PROMPT, partial: "empire/outputs/prompt", locals: { prompt: prompt }
    )
    return if prompt[:btus].nil?

    Turbo::StreamsChannel.broadcast_replace_to(
      stream, target: BTUS, partial: "empire/outputs/btus", locals: { btus: prompt[:btus] }
    )
  end
  private_class_method :broadcast_prompt

  # Whether the country's player has paused alerts. Resolved only for the
  # rare async kinds that need it, never per command output.
  def self.alerts_paused?(game:, country:)
    Country.joins(:game).find_by(games: { name: game }, name: country)&.user&.pause_alerts?
  end
  private_class_method :alerts_paused?
end
