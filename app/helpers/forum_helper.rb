# Helpers for the message board (AE1).
module ForumHelper
  include ForumEmbedsHelper

  # CommonMark to safe HTML for a post. Forum content is public and can be read
  # signed out, so the chain is deliberately belt-and-braces: Commonmarker
  # escapes raw HTML a poster writes (its safe mode), then the rendered HTML
  # passes through Rails' sanitizer with a narrow allowlist. Never html_safe on
  # the Markdown source.
  #
  # Game-reference tags (AE3) are handled here rather than in the markdown
  # step: each resolvable reference is replaced by a unique placeholder before
  # masking and rendering, and its embed HTML is substituted back in *after*
  # the sanitizer — the sanitizer's whitelist has no <figure>/<table>, which an
  # embed needs. The embed HTML comes from resolved game data, never from the
  # poster's text, so inserting it post-sanitizer cannot carry markup through.
  # References that cannot be resolved stay as literal text, not an error.
  def forum_markdown(text, mask_words: true)
    refs = GameReference.extract(text)
    embeds = {}

    working = text.to_s.dup
    refs.each_with_index do |ref, i|
      embed_html = game_reference_embed(ref)
      next if embed_html.nil?

      placeholder = "PEEMBEDTOKEN#{i}X"
      working = working.sub(ref.raw, placeholder)
      embeds[placeholder] = embed_html
    end

    if mask_words
      working = Masking.mask(working, mask_words: mask_words)
    end

    html = Commonmarker.to_html(
      working,
      options: {
        parse: { smart: true },
        extension: { autolink: true, strikethrough: true }
      }
    )
    html = sanitize(
      html,
      tags: %w[p br strong em del a ul ol li code pre blockquote h1 h2 h3 hr],
      attributes: %w[href title]
    )

    embeds.each { |placeholder, embed_html| html = html.gsub(placeholder, embed_html) }
    # `gsub` on a SafeBuffer returns a plain String, so the assembled result
    # loses its safe flag and `<%= %>` would re-escape every embed. The pieces
    # are all safe — the markdown went through `sanitize`, and each embed is an
    # already-escaped partial — so marking the assembly safe is correct.
    html.html_safe
  end
end
