module EmpireHelper
  # Empire sends a line as runs of text, some of them highlighted. Building the
  # tags here rather than in ERB keeps stray whitespace out of the transcript,
  # which renders in a monospace element where one spurious space is visible
  # and misaligns a map.
  def empire_runs(runs)
    safe_join(Array(runs).map { |run|
      run[:highlight] ? tag.em(run[:text].to_s, class: "empire-hl") : run[:text].to_s
    })
  end
end
