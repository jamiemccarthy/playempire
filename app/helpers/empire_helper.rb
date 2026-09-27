module EmpireHelper
  # Empire sends a line as runs of text, some of them highlighted. Building the
  # tags here rather than in ERB keeps stray whitespace out of the transcript,
  # which renders in a monospace element where one spurious space is visible
  # and misaligns a map.
  def empire_runs(runs)
    safe_join(Array(runs).map { |run|
      run[:highlight] ? tag.em(run[:text].to_s, class: "pe-transcript__own") : run[:text].to_s
    })
  end

  # One chunk of output as it appears in the transcript: a command's worth of
  # lines, the player's own command echoed back, or a single message.
  def empire_output(payload)
    case payload[:kind].to_s
    when "batch"
      safe_join(Array(payload[:lines]).map { |line| empire_transcript_line(line[:runs]) })
    when "echo"
      empire_message("> #{payload[:text]}", "echo")
    when "answer"
      tag.div(class: "pe-transcript__line pe-transcript__line--question") do
        safe_join([ "#{payload[:question].to_s.rstrip} ", tag.span(payload[:text].to_s, class: "pe-transcript__answer") ])
      end
    else
      empire_message(payload[:text].presence || payload[:detail], payload[:kind])
    end
  end

  # The transcript as it looked before this page load, restored from
  # Scrollback. Historical lines lose their highlighting — that formatting
  # isn't stored — but the words are exactly what was sent.
  def empire_scrollback(text)
    return "" if text.blank?

    safe_join(text.each_line.map { |line| tag.div(line.chomp, class: "pe-transcript__line") })
  end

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

  def empire_transcript_line(runs)
    tag.div(empire_runs(runs), class: "pe-transcript__line")
  end

  def empire_message(text, kind)
    tag.div(text.to_s, class: "pe-transcript__line pe-transcript__line--#{kind}")
  end
end
