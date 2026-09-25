# Helpers for the message board (AE1).
module ForumHelper
  # CommonMark to safe HTML for a post. Forum content is public and can be read
  # signed out, so the chain is deliberately belt-and-braces: Commonmarker
  # escapes raw HTML a poster writes (its safe mode), then the rendered HTML
  # passes through Rails' sanitizer with a narrow allowlist. Never html_safe on
  # the Markdown source.
  def forum_markdown(text)
    html = Commonmarker.to_html(
      text.to_s,
      options: {
        parse: { smart: true },
        extension: { autolink: true, strikethrough: true }
      }
    )
    sanitize(
      html,
      tags: %w[p br strong em del a ul ol li code pre blockquote h1 h2 h3 hr],
      attributes: %w[href title]
    )
  end
end
