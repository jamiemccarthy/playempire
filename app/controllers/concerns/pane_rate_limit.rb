# The per-country limit on the play page's reloading panes (map, nation, news
# and relations). A pane refresh the limit refuses answers 429 with
# Retry-After, which the play page tells apart from a 204 (the pane has nothing
# new, or can't be read just now) and reloads that pane once the wait is over
# (D-18). Each controller passes what a full page request gets instead.
module PaneRateLimit
  extend ActiveSupport::Concern

  LIMIT = 12
  WINDOW = 1.minute
  # How long the play page waits before trying a refused pane again. Rails'
  # limit runs in fixed windows that start at the first request, so the time
  # left in the current one isn't known; a refusal within it costs nothing,
  # and the page gives up after a bounded number of tries.
  RETRY_AFTER = 10.seconds

  class_methods do
    def pane_rate_limit(name:, &full_page)
      rate_limit to: LIMIT, within: WINDOW, name: name,
                 by: -> { @country.id }, with: -> { refuse_pane_refresh || instance_exec(&full_page) }
    end
  end

  private

  def refuse_pane_refresh
    return false unless turbo_frame_request?

    response.set_header("Retry-After", RETRY_AFTER.to_i.to_s)
    head :too_many_requests
    true
  end
end
