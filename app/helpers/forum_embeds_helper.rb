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
  # Raise it when a sector's or a unit's embed is drawn differently, whether in
  # its partial, WorldPicture or WorldMapsHelper, so no cached one is used.
  EMBED_VERSION = 1

  # Renders an embed for a resolved reference, or nil when the reference cannot
  # be shown. The resolver refuses a game that isn't finished, before the cache is
  # read, so this never leaks a running one.
  #
  # Showing a sector or a unit rebuilds the game's whole world, and a finished
  # game's never changes, so its HTML is cached. So is nil, for one that can't be
  # shown, which takes as long to find out.
  def game_reference_embed(ref)
    resolver = GameReferenceResolver.new(ref)
    key = resolver.cache_key
    return render_game_reference(resolver)&.html_safe if key.nil?

    Rails.cache.fetch([ "forum-embed", EMBED_VERSION, *key ]) { render_game_reference(resolver)&.to_str }&.html_safe
  end

  def render_game_reference(resolver)
    payload = resolver.resolve
    return nil if payload.nil?

    case payload[:kind]
    when :sector    then render "forum/embeds/sector",    payload: payload
    when :animation then render "forum/embeds/animation", payload: payload
    when :unit      then render "forum/embeds/unit",      payload: payload
    when :command   then render "forum/embeds/command",   payload: payload
    end
  end

  # Where a browser gets an animation: straight from the public assets domain,
  # which Cloudflare caches, or from Active Storage where there isn't one (test).
  def slice_image_url(slice)
    host = Rails.application.config.active_storage.asset_host
    host ? "#{host}/#{slice.file.key}" : url_for(slice.file)
  end
end
