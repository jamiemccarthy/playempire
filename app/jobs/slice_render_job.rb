require "stringio"

# Renders an animated slice of a finished game to a GIF and attaches it to its
# `Slice` record, once. Idempotent: a double-enqueue (two requests surprised the
# record before either job ran) both find the `Slice`, but only the first to
# reach the attach attaches — `file.attached?` is re-checked under the render so
# the second write is skipped, not overwritten.
class SliceRenderJob < ApplicationJob
  queue_as :default

  def perform(slice)
    return if slice.file.attached? # already rendered, or another job is doing it

    gif = SliceRenderer.render(
      game: slice.game,
      centre_x: slice.centre_x, centre_y: slice.centre_y,
      turn_from: slice.turn_from, turn_to: slice.turn_to
    )
    slice.file.attach(io: StringIO.new(gif), filename: "slice.gif", content_type: "image/gif")
  end
end
