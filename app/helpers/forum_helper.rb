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
    source = text.to_s
    refs = GameReference.extract(source)
    code_ranges = ForumHelper.markdown_code_ranges(source)
    embeds = {}
    swaps = []
    # Random per render, so a poster cannot type a placeholder into their post
    # and have an embed swapped in there. Letters and digits only, so Markdown,
    # masking, and the sanitizer all pass it through as one plain word.
    placeholder_key = SecureRandom.hex(8)

    # Every position is measured in `source`, which is never modified, so it
    # stays comparable with `code_ranges` however many references precede it.
    cursor = 0
    refs.each_with_index do |ref, i|
      start = source.index(ref.raw, cursor)
      cursor = start + ref.raw.length

      # A reference inside a code span, fenced block, or indented code block is
      # the poster showing the literal tag, so it stays as text, not an embed.
      next if code_ranges.any? { |range| range.cover?(start) }

      embed_html = game_reference_embed(ref)
      next if embed_html.nil?

      placeholder = "PEEMBEDTOKEN#{placeholder_key}X#{i}X"
      swaps << [ start, ref.raw.length, placeholder ]
      embeds[placeholder] = embed_html
    end

    # Swapping from the last reference back to the first leaves the positions
    # of the earlier ones unchanged.
    working = source.dup
    swaps.reverse_each { |start, length, placeholder| working[start, length] = placeholder }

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

  # Index ranges of `text` that CommonMark renders as code — fenced code
  # blocks, indented code blocks, and inline code spans. `forum_markdown` uses
  # these to decide which game-reference tags are the poster's literal text
  # rather than a request for an embed. The ranges are only ever used to
  # *skip* an embed, so erring on the side of calling more text "code" is safe.
  def self.markdown_code_ranges(text)
    ranges = []
    lines = text.to_s.lines
    line_starts = []
    pos = 0
    lines.each do |line|
      line_starts << pos
      pos += line.length
    end
    total = pos

    # Fenced code blocks: a ``` or ~~~ opening fence through its matching
    # closing fence (a run of at least as many of the same character).
    i = 0
    while i < lines.length
      if (m = lines[i].match(/\A {0,3}(`{3,}|~{3,})/))
        char = m[1][0]
        min = m[1].length
        close = nil
        j = i + 1
        while j < lines.length
          if lines[j].match?(/\A {0,3}#{char}{#{min},}[ \t]*\r?\n?\z/)
            close = j
            break
          end
          j += 1
        end
        content_start = line_starts[i] + lines[i].length
        content_end = close ? line_starts[close] : total
        ranges << (content_start...content_end)
        i = close ? close + 1 : lines.length
      else
        i += 1
      end
    end

    # Indented code blocks: a line starting with four or more spaces or a tab,
    # continuing through following lines that are blank or equally indented.
    i = 0
    while i < lines.length
      if code_line?(lines[i])
        j = i
        while j < lines.length - 1
          nxt = lines[j + 1]
          break unless code_line?(nxt) || blank_line?(nxt)
          break if blank_line?(nxt) && (j + 2 >= lines.length || !code_line?(lines[j + 2]))
          j += 1
        end
        ranges << (line_starts[i]...(line_starts[j] + lines[j].length))
        i = j + 1
      else
        i += 1
      end
    end

    # Inline code spans: a run of backticks opened and closed by the same count.
    scan = 0
    while (m = text.to_s.match(/(`+)(.*?)\1/, scan))
      ranges << (m.begin(0)...m.end(0))
      scan = m.end(0)
    end

    ranges
  end

  def self.code_line?(line)
    line.match?(/\A(?: {4,}|\t)/) && line !~ /\A[ \t]*\r?\n?\z/
  end
  private_class_method :code_line?

  def self.blank_line?(line)
    line.match?(/\A[ \t]*\r?\n?\z/)
  end
  private_class_method :blank_line?
end
