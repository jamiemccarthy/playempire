# Renders an animated slice of a finished game to a GIF and attaches it to its
# `Slice` record, once for each look.
#
# Every view of a post asks for this until the slice is drawn. While one job for
# a slice is waiting or running, Solid Queue throws any other away. The duration
# is only for a job that dies without letting go: after that long, the next view
# can queue another.
class SliceRenderJob < ApplicationJob
  # Its worker has one thread and takes nothing else (config/queue.yml).
  queue_as :animations
  limits_concurrency to: 1, key: ->(slice) { slice }, duration: 1.hour, on_conflict: :discard

  def perform(slice)
    return if slice.drawn?

    gif = SliceRenderer.render(
      game: slice.game,
      centre_x: slice.centre_x, centre_y: slice.centre_y, size: slice.size,
      turn_from: slice.turn_from, turn_to: slice.turn_to
    )
    slice.attach_gif(gif)
  end
end
