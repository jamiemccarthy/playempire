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

  private

  def empire_transcript_line(runs)
    tag.div(empire_runs(runs), class: "pe-transcript__line")
  end

  def empire_message(text, kind)
    tag.div(text.to_s, class: "pe-transcript__line pe-transcript__line--#{kind}")
  end
end
