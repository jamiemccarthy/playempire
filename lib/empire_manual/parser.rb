module EmpireManual
  # A single parsed manual page.
  Page = Struct.new(
    :klass, :title, :name, :summary, :level, :synopsis, :see_also, :body,
    keyword_init: true
  )

  # Parses the roff-like markup of Empire's .t manual source files into a
  # Page struct with metadata and an HTML body string.
  #
  # The parser has no Rails dependency — it takes a string and returns a
  # Struct. Pass +known_topics+ (an array of lowercased page names) to limit
  # cross-links to topics that actually have pages; when nil, every
  # +info <word>+ phrase becomes a link.
  class Parser
    class UnknownMarker < StandardError; end

    # Markers recognised in normal (non-preformatted) mode.
    KNOWN_MARKERS = %w[
      .TH .NA .LV .SY .SA
      .L .EX
      .NF .FI .nf .fi
      .s1 .sp .ce .AB
      .de .ig .. .
      .in .br .ne .ps .ll .eo .ec .tr .ti
    ].to_h { |m| [ m, true ] }.freeze

    # Unicode private-use placeholders for font tags. They survive
    # html_escape and are swapped for real tags afterwards.
    EM_OPEN     = "\uE000"
    EM_CLOSE    = "\uE001"
    STRONG_OPEN = "\uE002"
    STRONG_CLOSE = "\uE003"

    def self.parse(text, filename:, known_topics: nil)
      new(text, filename:, known_topics:).parse
    end

    def initialize(text, filename:, known_topics: nil)
      @text = text
      @filename = filename
      @known_topics = known_topics&.map(&:downcase)
    end

    def parse
      @klass = nil
      @title = nil
      @name = nil
      @summary = nil
      @level = nil
      @synopsis = nil
      @see_also = []

      @body_parts = []
      @paragraph = []
      @pre_mode = nil        # nil, :nf, or :ce
      @pre_lines = []
      @ce_remaining = 0
      @skip_until_dd = false

      @text.each_line do |raw|
        process_line(raw.chomp)
      end

      flush_paragraph
      flush_pre

      Page.new(
        klass: @klass,
        title: @title,
        name: @name,
        summary: @summary,
        level: @level,
        synopsis: @synopsis,
        see_also: @see_also,
        body: @body_parts.join("\n")
      )
    end

    private

    # ── Line dispatch ──────────────────────────────────────────────────────

    def process_line(line)
      if @skip_until_dd
        @skip_until_dd = false if line == ".."
        return
      end

      return if line.start_with?('.\\"')  # comment
      return if line.start_with?('\"')    # comment (no leading dot)

      if line.start_with?(".")
        process_marker(line)
      else
        process_text_line(line)
      end
    end

    def process_text_line(line)
      if @pre_mode == :nf
        @pre_lines << line
      elsif @pre_mode == :ce
        @pre_lines << line
        @ce_remaining -= 1
        if @ce_remaining <= 0
          flush_pre
          @pre_mode = nil
        end
      else
        @paragraph << line
      end
    end

    def process_marker(line)
      marker = line.split(/\s/, 2).first

      unless KNOWN_MARKERS.key?(marker)
        raise UnknownMarker,
              "Unknown marker '#{marker}' in #{@filename}"
      end

      # Inside a .NF/.fi block, most markers are no-ops or blank lines.
      if @pre_mode == :nf
        case marker
        when ".FI", ".fi"
          flush_pre
          @pre_mode = nil
        when ".s1", ".sp", ".AB"
          @pre_lines << ""
        end
        return
      end

      case marker
      when ".TH" then parse_th(line)
      when ".NA" then parse_na(line)
      when ".LV" then parse_lv(line)
      when ".SY" then parse_sy(line)
      when ".SA" then parse_sa(line)
      when ".L"
        flush_paragraph
        @body_parts << render_heading(parse_argument(argument_after(line, ".L")))
      when ".EX"
        flush_paragraph
        rest = parse_argument(argument_after(line, ".EX"))
        @body_parts << render_example(rest) unless rest.nil? || rest.empty?
      when ".NF", ".nf"
        flush_paragraph
        @pre_mode = :nf
        @pre_lines = []
      when ".FI", ".fi"
        # Stray .fi outside a .NF block — ignore.
      when ".s1", ".sp", ".AB"
        flush_paragraph
      when ".ce"
        flush_paragraph
        rest = line.sub(/^\.ce\s*/, "").strip
        @pre_mode = :ce
        @pre_lines = []
        @ce_remaining = rest.empty? ? 1 : rest.to_i
      when ".de", ".ig"
        @skip_until_dd = true
      when ".in", ".br", ".ne", ".ps", ".ll", ".eo", ".ec", ".tr", ".ti"
        # Formatting no-ops — roff indentation, breaks, point size, etc.
      when ".", ".."
        # Null command or stray end-of-definition — ignore.
      end
    end

    # ── Metadata extraction ────────────────────────────────────────────────

    def parse_th(line)
      rest = argument_after(line, ".TH")
      parts = rest.to_s.split(/\s+/, 2)
      @klass = parts[0]
      @title = process_metadata_text(parse_argument(parts[1] || ""))
    end

    def parse_na(line)
      rest = argument_after(line, ".NA")
      parts = rest.to_s.split(/\s+/, 2)
      @name = parts[0]
      @summary = process_metadata_text(parse_argument(parts[1] || ""))
    end

    def parse_lv(line)
      @level = argument_after(line, ".LV")&.strip
    end

    def parse_sy(line)
      @synopsis = process_metadata_text(parse_argument(argument_after(line, ".SY") || ""))
    end

    def parse_sa(line)
      raw = parse_argument(argument_after(line, ".SA") || "")
      @see_also = raw.split(",").map(&:strip).reject(&:empty?)
                   .map { |t| process_metadata_text(t) }
    end

    # ── Argument helpers ───────────────────────────────────────────────────

    # Returns the text after ".MARKER " on a line, or "" if nothing follows.
    def argument_after(line, marker)
      line.sub(/^#{Regexp.escape(marker)}\s+/, "")
    end

    # If +text+ starts with a double quote, returns the content between the
    # opening and closing quotes. Otherwise returns +text+ as-is (the
    # unquoted remainder of the line).
    def parse_argument(text)
      text = text.to_s.strip
      if text.start_with?('"')
        # Find the closing quote.
        if text.end_with?('"') && text.length > 1
          text[1..-2]
        else
          text[1..]
        end
      else
        text
      end
    end

    # ── Flush helpers ──────────────────────────────────────────────────────

    def flush_paragraph
      return if @paragraph.empty?
      text = @paragraph.join(" ")
      @body_parts << %(<p>#{render_body_text(text)}</p>)
      @paragraph = []
    end

    def flush_pre
      return if @pre_lines.nil? || @pre_lines.empty?
      content = @pre_lines.map { |l| render_pre_text(l) }.join("\n")
      @body_parts << "<pre>#{content}</pre>"
      @pre_lines = []
    end

    # ── Rendering ──────────────────────────────────────────────────────────

    def render_heading(text)
      html = process_escapes(text)
      html = html_escape(html)
      html = restore_font_tags(html)
      "<h2>#{html}</h2>"
    end

    def render_example(text)
      html = process_escapes(text)
      html = html_escape(html)
      html = restore_font_tags(html)
      "<pre><code>#{html}</code></pre>"
    end

    def render_pre_text(text)
      html = process_escapes(text)
      html = html_escape(html)
      html = restore_font_tags(html)
      html
    end

    def render_body_text(text)
      html = process_escapes(text)
      html = html_escape(html)
      html = add_cross_links(html)
      html = restore_font_tags(html)
      html
    end

    # For metadata fields: process text escapes, strip font placeholders
    # (no HTML tags in metadata), no HTML-escaping (ERB handles that).
    def process_metadata_text(text)
      html = process_escapes(text)
      html
        .gsub(EM_OPEN, "")
        .gsub(EM_CLOSE, "")
        .gsub(STRONG_OPEN, "")
        .gsub(STRONG_CLOSE, "")
    end

    # ── Escape processing ──────────────────────────────────────────────────
    #
    # Walks the string left-to-right, consuming each escape sequence whole
    # before advancing. Font escapes push/pop a stack so that \*(pF (previous
    # font) closes whichever tag was opened. HTML tag output uses placeholder
    # characters that survive html_escape and are restored later.

    def process_escapes(text)
      stack = []
      out = +""
      i = 0
      len = text.length

      while i < len
        ch = text[i]
        if ch != "\\"
          out << ch
          i += 1
          next
        end

        # Two-char lookups first (longest matches), then single-char fallback.
        case
        when text[i, 5] == "\\*(iF", text[i, 5] == "\\*(fI"
          out << EM_OPEN
          stack.push(:em)
          i += 5
        when text[i, 5] == "\\*(bF", text[i, 5] == "\\*(fB"
          out << STRONG_OPEN
          stack.push(:strong)
          i += 5
        when text[i, 5] == "\\*(pF", text[i, 5] == "\\*(fP"
          out << (stack.pop == :strong ? STRONG_CLOSE : EM_CLOSE)
          i += 5
        when text[i, 3] == "\\*Q"
          out << "\u201C"  # left double quote
          i += 3
        when text[i, 3] == "\\*U"
          out << "\u201D"  # right double quote
          i += 3
        when text[i, 4] == "\\(mu"
          out << "\u03BC"  # μ
          i += 4
        when text[i, 4] == "\\(dq"
          out << '"'
          i += 4
        when text[i, 4] == "\\(bu"
          out << "\u2022"  # •
          i += 4
        when text[i, 2] == "\\e"
          out << "\\"
          i += 2
        when text[i, 2] == "\\\\"
          out << "\\"
          i += 2
        when text[i, 2] == "\\&"
          i += 2  # zero-width non-printing — produce nothing
        when text[i, 2] == "\\-"
          out << "\u2212"  # minus sign
          i += 2
        when text[i, 2] == "\\ "
          out << " "
          i += 2
        when text[i, 2] == "\\0"
          i += 2  # digit-width space — produce nothing
        when text[i, 2] == "\\("
          # Unknown \(xx two-char special — drop the backslash, keep ( and next char.
          out << "("
          i += 2
        when i + 1 < len
          # Unknown single-char escape — drop the backslash, keep the character.
          out << text[i + 1]
          i += 2
        else
          out << "\\"
          i += 1
        end
      end

      out
    end

    # ── HTML escaping ──────────────────────────────────────────────────────

    def html_escape(text)
      text
        .gsub("&", "&amp;")
        .gsub("<", "&lt;")
        .gsub(">", "&gt;")
        .gsub('"', "&quot;")
        .gsub("'", "&#39;")
    end

    def restore_font_tags(text)
      text
        .gsub(EM_OPEN, "<em>")
        .gsub(EM_CLOSE, "</em>")
        .gsub(STRONG_OPEN, "<strong>")
        .gsub(STRONG_CLOSE, "</strong>")
    end

    # ── Cross-links ────────────────────────────────────────────────────────
    #
    # The phrase "info <topic>" in the prose (as in "See info lmine for more
    # details") becomes a link to /manual/<topic>. When @known_topics is set,
    # only known page names are linked; otherwise every "info <word>" links.

    def add_cross_links(text)
      text.gsub(/\binfo\s+([A-Za-z][A-Za-z0-9_-]*)/) do |match|
        topic = Regexp.last_match(1)
        href = topic.downcase
        if @known_topics.nil? || @known_topics.include?(href)
          %(<a href="/manual/#{href}">#{match}</a>)
        else
          match
        end
      end
    end
  end
end
