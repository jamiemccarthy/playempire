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
  # A post embeds one game reference, the first that isn't in code, and any
  # others stay as text: showing one for the first time rebuilds the game's whole
  # world, and a thread shows all of its posts at once. A reference that can't be resolved
  # stays as text too, and so does one inside a link. Neither is an error.
  #
  # The reference is replaced by a unique placeholder before masking and
  # rendering, and its embed HTML is substituted back in *after* the sanitizer —
  # the sanitizer's whitelist has no <figure>/<table>, which an embed needs. The
  # embed HTML comes from resolved game data, never from the poster's text, so
  # inserting it post-sanitizer cannot carry markup through.
  def forum_markdown(text, mask_words: true)
    source = text.to_s
    start, ref = ForumHelper.reference_to_embed(source)
    embed_html = game_reference_embed(ref) if ref
    return forum_html(source, mask_words: mask_words) if embed_html.nil?

    # Random per render, so a poster cannot type a placeholder into their post
    # and have an embed swapped in there. Letters and digits only, so Markdown,
    # masking, and the sanitizer all pass it through as one plain word.
    placeholder = "PEEMBEDTOKEN#{SecureRandom.hex(8)}X"
    html = forum_html(source.dup.tap { |copy| copy.bytesplice(start, ref.raw.bytesize, placeholder) }, mask_words: mask_words)
    return forum_html(source, mask_words: mask_words) if ForumHelper.in_link?(html, placeholder)

    # Keep the block form: gsub inserts the block's value exactly as it is. A
    # string replacement would read \0, \& and \` in the embed — which carries
    # player-typed game data — as references to the match, pasting in the
    # placeholder or the post text before it.
    html = html.gsub(placeholder) { embed_html }
    # `gsub` on a SafeBuffer returns a plain String, so the assembled result
    # loses its safe flag and `<%= %>` would re-escape every embed. The pieces
    # are all safe — the markdown went through `sanitize`, and each embed is an
    # already-escaped partial — so marking the assembly safe is correct.
    html.html_safe
  end

  # A post's Markdown as sanitized HTML, with no embed. Serious words are masked
  # even when `mask_words` is false.
  def forum_html(source, mask_words:)
    sanitize(
      Commonmarker.to_html(Masking.mask(source, mask_words: mask_words), options: MARKDOWN_OPTIONS),
      tags: %w[p br strong em del a ul ol li code pre blockquote h1 h2 h3 hr],
      attributes: %w[href title]
    )
  end

  # Whether `word` is in a link's words or in any attribute of `html`, where an
  # embed can't go: it is a figure, with quotation marks and links of its own.
  # This looks at the finished HTML because only that says what became a link: an
  # address can also be bare, or defined on another line of the post.
  def self.in_link?(html, word)
    Nokogiri::HTML5.fragment(html).css("*").any? do |element|
      element.attribute_nodes.any? { |attribute| attribute.value.include?(word) } ||
        (element.name == "a" && element.text.include?(word))
    end
  end

  # The first game reference in `text` that isn't in code, with the byte it
  # starts at, or nil. One in a code span or a code block is the poster showing
  # the literal tag.
  def self.reference_to_embed(text)
    refs = GameReference.extract(text)
    return if refs.empty?

    code_ranges = markdown_code_ranges(text)
    cursor = 0
    refs.each do |ref|
      start = text.byteindex(ref.raw, cursor)
      return [ start, ref ] if code_ranges.none? { |range| range.cover?(start) }

      cursor = start + ref.raw.bytesize
    end
    nil
  end

  # Byte ranges of `text` that CommonMark renders as code: code blocks (fenced
  # or indented, at any depth inside quotes and lists) and inline code spans.
  # `reference_to_embed` uses these to tell which game-reference tags are the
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
