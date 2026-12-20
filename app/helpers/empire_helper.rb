module EmpireHelper
  # A sector coordinate in Empire's output: "12,-4". It is not preceded by a
  # word character, digit, colon, comma, period or minus sign, and not followed
  # by a word character, colon, period-digit, or a comma and more number, so
  # neither a range ("-5:5,-3:3"), a list ("1,2,3,4") nor part of a longer
  # number run ("1.5,2") matches.
  EMPIRE_COORDINATE = /(?<![\w:,.\-])(-?\d{1,5}),(-?\d{1,5})(?![\w:]|\.\d|,[\d-])/

  # Empire's notice that its mailbox holds something: "You have a new telegram
  # waiting ...", "You have two new telegrams waiting ..." after a command, or
  # "[new tele]", "[3 new teles]" when one arrives (src/lib/player/player.c,
  # src/lib/subs/wu.c). The match is the words that become the link.
  EMPIRE_TELEGRAM_NOTICE = /new telegrams?(?= waiting \.\.\.)|(?<=\[)(?:\d+ )?new teles?(?=\])/

  # The gateway's answer to `telegram`, `announce`, `wall` and the like names
  # the pane where players' messages are (gateway/lib/empire/interceptions.rb).
  MESSAGES_PANE = /\bMessages pane\b/

  TRANSCRIPT_LINK = Regexp.union(EMPIRE_TELEGRAM_NOTICE, MESSAGES_PANE)

  # Empire sends a line as runs of text, some of them highlighted. Building the
  # tags here rather than in ERB keeps stray whitespace out of the transcript,
  # which renders in a monospace element where one spurious space is visible
  # and misaligns a map.
  def empire_runs(runs)
    safe_join(Array(runs).map { |run|
      text = empire_linked_text(run[:text].to_s)
      run[:highlight] ? tag.em(text, class: "pe-transcript__own") : text
    })
  end

  # Text with its links. Empire's new-telegram notice becomes a button that
  # puts `read` in the command field, leaving sending to the player (D-57);
  # "Messages pane" opens that pane's modal (command#openMessages); each sector
  # coordinate becomes a button for the map pane.
  def empire_linked_text(text)
    pieces = []
    position = 0
    text.scan(TRANSCRIPT_LINK) do
      match = Regexp.last_match
      pieces << empire_linked_coordinates(text[position...match.begin(0)])
      pieces << empire_transcript_link(match[0])
      position = match.end(0)
    end
    return empire_linked_coordinates(text) if pieces.empty?

    pieces << empire_linked_coordinates(text[position..])
    safe_join(pieces)
  end

  # Text with each sector coordinate turned into a button that the map pane
  # answers (map_interaction_controller.js). Empire's sectors always have x + y
  # even, so a pair with odd parity is left as text. The match only changes how
  # the text is shown: nothing is read, stored or sent from it (D-17). Text
  # is escaped by safe_join and tag, never marked safe.
  def empire_linked_coordinates(text)
    pieces = []
    position = 0
    text.scan(EMPIRE_COORDINATE) do
      match = Regexp.last_match
      x = match[1].to_i
      y = match[2].to_i
      next unless (x + y).even?

      pieces << text[position...match.begin(0)]
      pieces << tag.button(match[0], type: "button", class: "pe-transcript__coord",
                                     data: { coordinate_x: x, coordinate_y: y })
      position = match.end(0)
    end
    return text if pieces.empty?

    pieces << text[position..]
    safe_join(pieces)
  end

  # One chunk of output as it appears in the transcript: a command's worth of
  # lines, the player's own command echoed back, or a single message.
  # alert: false leaves flash and inform lines unmarked, for a player who
  # paused alerts (R-94).
  def empire_output(payload, alert: true)
    case payload[:kind].to_s
    when "batch"
      safe_join(Array(payload[:lines]).map { |line| empire_transcript_line(line[:runs]) })
    when "echo"
      empire_message("> #{payload[:text]}", "echo")
    when "answer"
      tag.div(class: "pe-transcript__line pe-transcript__line--question") do
        safe_join([ "#{payload[:question].to_s.rstrip} ", tag.span(payload[:text].to_s, class: "pe-transcript__answer") ])
      end
    when "flash", "inform", "exit"
      empire_message(empire_linked_text(payload[:text].to_s), payload[:kind], alert: alert)
    else
      "".html_safe
    end
  end

  # Output with where it was saved in the scrollback (Scrollback.append!), by
  # which transcript_controller.js finds output that never arrived. Output that
  # was not saved, such as a batch with no lines, carries nothing.
  def empire_saved_output(payload, saved_at:, alert: true)
    output = empire_output(payload, alert: alert)
    return output unless saved_at

    tag.div(output, data: { scrollback_from: saved_at.begin, scrollback_to: saved_at.end })
  end

  # The transcript as it looked before this page load, or the part of it an
  # open page missed (TranscriptsController), restored from
  # Scrollback. Historical lines lose their highlighting — that formatting
  # isn't stored — but the words are exactly what was sent.
  def empire_scrollback(text)
    return "" if text.blank?

    safe_join(text.each_line.map { |line|
      line = line.chomp
      if line.start_with?("> ")
        # The player's own echoed command ("> move ...") is not Empire's output.
        tag.div(line, class: "pe-transcript__line")
      else
        tag.div(empire_linked_text(line), class: "pe-transcript__line")
      end
    })
  end

  # The kinds of line that count as an alert while the tab is hidden (R-94).
  # Marked with data-alert so tab_alerts_controller.js never reads the text.
  ALERT_KINDS = %w[flash inform].freeze

  # The heading shown while Empire waits for an answer: "Move in progress".
  # `word` is the command as the player typed it, perhaps abbreviated, so it
  # is resolved the way Empire resolves it; without one (a gateway that has
  # not reported it) the heading is generic.
  def empire_running_command_title(word)
    name = word.presence && (EmpireCommands::PrefixResolver.resolve(word.downcase)&.name || word.downcase)
    name ? "#{name.capitalize} in progress" : "Command in progress"
  rescue EmpireCommands::PrefixResolver::AmbiguousError
    "#{word.downcase.capitalize} in progress"
  end

  private

  def empire_transcript_link(words)
    if words.match?(MESSAGES_PANE)
      tag.button(words, type: "button", class: "pe-transcript__link", data: { action: "command#openMessages" })
    else
      tag.button(words, type: "button", class: "pe-transcript__link", title: "Put read in the command field",
                        data: { action: "command#prefill", command_text_param: "read" })
    end
  end

  def empire_transcript_line(runs)
    tag.div(empire_runs(runs), class: "pe-transcript__line")
  end

  def empire_message(text, kind, alert: true)
    data = alert && ALERT_KINDS.include?(kind.to_s) ? { alert: kind } : {}
    tag.div(text.to_s, class: "pe-transcript__line pe-transcript__line--#{kind}", data: data)
  end

  # An amount from Empire's budget with thousands separated, keeping the sign
  # Empire printed: "+4121" → "+4,121", "791021" → "791,021".
  def budget_amount(amount)
    sign = amount[/\A[+-]/].to_s
    sign + number_with_delimiter(amount.delete_prefix(sign))
  end
end
