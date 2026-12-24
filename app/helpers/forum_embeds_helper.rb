# Renderers for embeds of a finished game's history (D-42), and the bridge that
# substitutes them into a rendered forum post.
#
# The embeds:
#   sector    — a window of the world map at a turn, ownership-coloured
#   animation — the same window over a range of turns, as an image
#   unit      — one unit's record at a turn
#   command   — one journaled command and the output it produced
#
# Each renders from snapshot/journal data (WorldSnapshot/Command) with no live
# game. The HTML is re-inserted into the forum post *after* markdown and the
# sanitizer have run — the sanitizer whitelist does not include the tables and
# figures an embed needs — so the embed HTML must never be built from the
# poster's own text. It is built entirely from resolved game data below, and
# CSS/class names only. The rendered partial is already ERB-escaped, so it is
# marked html_safe before being gsub'd into the sanitized post — without that,
# the SafeBuffer re-escapes every embed.
module ForumEmbedsHelper
  # Renders an embed for a resolved reference, or nil when the reference cannot
  # be shown. `resolve` already applied the visibility rule (finished games
  # public, running games admin-only), so this never leaks a running game to a
  # player in it.
  def game_reference_embed(ref, viewer: current_user)
    payload = GameReferenceResolver.resolve(ref, viewer: viewer)
    return nil if payload.nil?

    html = case payload[:kind]
    when :sector    then render "forum/embeds/sector",    payload: payload
    when :animation then render "forum/embeds/animation", payload: payload
    when :unit      then render "forum/embeds/unit",      payload: payload
    when :command   then render "forum/embeds/command",   payload: payload
    end
    html&.html_safe
  end

  # Where a browser gets an animation. A finished game's comes straight from the
  # public assets domain, which Cloudflare caches. A running game's, which only
  # an admin may see, goes through SlicesController, as does every one where
  # there is no assets domain (test).
  def slice_image_url(slice)
    host = Rails.application.config.active_storage.asset_host
    return game_slice_path(slice.game, slice) unless host && slice.game.finished?

    "#{host}/#{slice.file.key}"
  end
end
