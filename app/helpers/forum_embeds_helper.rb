# Renderers for embeds of a finished game's history (AE4), and the bridge that
# substitutes them into a rendered forum post (AE3).
#
# The four embeds:
#   sector  — a window of the world map at a turn, ownership-coloured
#   unit    — one unit's record at a turn
#   command — one journaled command and the output it produced
#   slice   — the window animated over a turn range, as an image (AE5)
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
    when :sector  then render "forum/embeds/sector",  payload: payload
    when :unit    then render "forum/embeds/unit",    payload: payload
    when :command then render "forum/embeds/command", payload: payload
    when :slice   then render "forum/embeds/slice",   payload: payload
    end
    html&.html_safe
  end
end
