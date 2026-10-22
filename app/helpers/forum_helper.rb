# Helpers for the message board (D-42).
module ForumHelper
  # How the forum names an author: their display name, never their account
  # (D-65). A post from before display names existed has none.
  def forum_author_name(user)
    user&.display_name.presence || "A player with no display name"
  end

  include ForumEmbedsHelper

  # How a post's Markdown is parsed and rendered. `markdown_code_ranges` parses
  # with these same options, so it agrees with the renderer about what is code.
  MARKDOWN_OPTIONS = {
    parse: { smart: true },
    extension: { autolink: true, strikethrough: true }
  }.freeze

  # CommonMark to safe HTML for a post. Forum content is public and can be read
  # signed out, so the chain is deliberately belt-and-braces: Commonmarker
  # drops raw HTML a poster writes (its default safe mode; posts are Markdown
  # only) and empties unsafe link URLs, then the rendered HTML passes through
  # Rails' sanitizer with a narrow allowlist. Never html_safe on the Markdown
  # source.
  #
  # Game-reference tags are handled here rather than in the markdown
  # step: each resolvable reference is replaced by a unique placeholder before
  # masking and rendering, and its embed HTML is substituted back in *after*
  # the sanitizer — the sanitizer's whitelist has no <figure>/<table>, which an
  # embed needs. The embed HTML comes from resolved game data, never from the
  # poster's text, so inserting it post-sanitizer cannot carry markup through.
  # References that cannot be resolved stay as literal text, not an error.
  def forum_markdown(text, mask_words: true)
    source = text.to_s
    refs = GameReference.extract(source)
    code_ranges = ForumHelper.markdown_code_ranges(source)
    embeds = {}
    swaps = []
    # Random per render, so a poster cannot type a placeholder into their post
    # and have an embed swapped in there. Letters and digits only, so Markdown,
    # masking, and the sanitizer all pass it through as one plain word.
    placeholder_key = SecureRandom.hex(8)

    # Every position is a byte offset into `source`, which is never modified,
    # so it stays comparable with the byte offsets in `code_ranges` however
    # many references precede it.
    cursor = 0
    refs.each_with_index do |ref, i|
      start = source.byteindex(ref.raw, cursor)
      cursor = start + ref.raw.bytesize

      # A reference inside a code span, fenced block, or indented code block is
      # the poster showing the literal tag, so it stays as text, not an embed.
      next if code_ranges.any? { |range| range.cover?(start) }

      embed_html = game_reference_embed(ref)
      next if embed_html.nil?

      placeholder = "PEEMBEDTOKEN#{placeholder_key}X#{i}X"
      swaps << [ start, ref.raw.bytesize, placeholder ]
      embeds[placeholder] = embed_html
    end

    # Swapping from the last reference back to the first leaves the positions
    # of the earlier ones unchanged.
    working = source.dup
    swaps.reverse_each { |start, length, placeholder| working.bytesplice(start, length, placeholder) }

    if mask_words
      working = Masking.mask(working, mask_words: mask_words)
    end

    html = Commonmarker.to_html(working, options: MARKDOWN_OPTIONS)
    html = sanitize(
      html,
      tags: %w[p br strong em del a ul ol li code pre blockquote h1 h2 h3 hr],
      attributes: %w[href title]
    )

    # Keep the block form: gsub inserts the block's value exactly as it is. A
    # string replacement would read \0, \& and \` in the embed — which carries
    # player-typed game data — as references to the match, pasting in the
    # placeholder or the post text before it.
    embeds.each { |placeholder, embed_html| html = html.gsub(placeholder) { embed_html } }
    # `gsub` on a SafeBuffer returns a plain String, so the assembled result
    # loses its safe flag and `<%= %>` would re-escape every embed. The pieces
    # are all safe — the markdown went through `sanitize`, and each embed is an
    # already-escaped partial — so marking the assembly safe is correct.
    html.html_safe
  end

  # Byte ranges of `text` that CommonMark renders as code: code blocks (fenced
  # or indented, at any depth inside quotes and lists) and inline code spans.
  # `forum_markdown` uses these to decide which game-reference tags are the
  # poster's literal text rather than a request for an embed.
  #
  # Commonmarker reports where each node sits in the source as a line and a
  # byte column, both counted from 1, inclusive at both ends. A code block
  # always fills whole lines apart from any `>` or list markers before it, so
  # its range runs from the start of its first line to the end of its last.
  def self.markdown_code_ranges(text)
    source = text.to_s

    # Byte offset where each line starts. CommonMark ends a line at \r\n, \r,
    # or \n, so split the same way to keep line numbers in step with it.
    line_starts = [ 0 ]
    source.scan(/[^\r\n]*(?:\r\n|\r|\n)/) { line_starts << line_starts.last + Regexp.last_match(0).bytesize }
    line_start = ->(line) { line_starts[line - 1] || source.bytesize }

    ranges = []
    Commonmarker.parse(source, options: MARKDOWN_OPTIONS).walk do |node|
      pos = node.source_position
      case node.type
      when :code
        first = line_start.(pos[:start_line]) + pos[:start_column] - 1
        last = line_start.(pos[:end_line]) + pos[:end_column] - 1
        ranges << (first..last)
      when :code_block
        ranges << (line_start.(pos[:start_line])...line_start.(pos[:end_line] + 1))
      end
    end
    ranges
  end
end
