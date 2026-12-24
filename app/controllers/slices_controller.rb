# Serves an animated sector embed (D-42) as an image, for a page that can't link
# straight to the public file (ForumEmbedsHelper#slice_image_url). Gated by the same
# GameHistoryAccess rule as snapshots and the timeline (D-36): a finished game's
# slice is public, a running game's is admin-only. The redirect points the
# browser at the file wherever Active Storage stored it — R2 in dev and prod,
# disk in test — rather than streaming the bytes through Rails.
class SlicesController < ApplicationController
  include GameHistoryAccess

  allow_unauthenticated_access

  def show
    @game = Game.find_by!(name: params[:game_name])
    require_history_access!

    slice = @game.slices.find(params[:id])
    if slice.drawn?
      redirect_to url_for(slice.file)
    else
      # Not rendered yet; the job is (or was) enqueued when the reference was
      # resolved. Re-render the request once the job has filled it in.
      head :accepted
    end
  end
end
