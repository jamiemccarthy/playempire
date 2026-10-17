require "rails_helper"

# The forum markdown renderer's code-region detection: which parts of a
# post CommonMark will render as code, so game-reference tags there stay as the
# poster's literal text rather than becoming an embed.
RSpec.describe ForumHelper, type: :helper do
  # R-50
  describe ".markdown_code_ranges" do
    # Whether the first occurrence of `needle` in `text` sits in a code range.
    # The ranges are byte offsets, so the needle is located by byte too.
    def covered?(text, needle)
      start = text.byteindex(needle)
      described_class.markdown_code_ranges(text).any? { |range| range.cover?(start) }
    end

    it "does not mark a plain-text reference as code" do
      expect(covered?("the pivot [[game:a|sector:1,1]]", "[[game:a|sector:1,1]]")).to be false
    end

    it "marks a reference inside an inline code span" do
      expect(covered?("see `[[game:a|sector:1,1]]`", "[[game:a|sector:1,1]]")).to be true
    end

    it "does not mark a reference that follows a closed code span" do
      expect(covered?("`code` then [[game:a|sector:1,1]]", "[[game:a|sector:1,1]]")).to be false
    end

    it "marks a reference inside a fenced code block" do
      expect(covered?("```\n[[game:a|sector:1,1]]\n```", "[[game:a|sector:1,1]]")).to be true
    end

    it "marks a reference inside a tilde fenced code block" do
      expect(covered?("~~~\n[[game:a|sector:1,1]]\n~~~", "[[game:a|sector:1,1]]")).to be true
    end

    it "marks a reference inside an unclosed fenced block as code to the end" do
      expect(covered?("```\n[[game:a|sector:1,1]]", "[[game:a|sector:1,1]]")).to be true
    end

    it "marks a reference inside an indented code block" do
      expect(covered?("    [[game:a|sector:1,1]]", "[[game:a|sector:1,1]]")).to be true
    end

    it "leaves a reference on a following paragraph alone" do
      text = "    indented line\n\n[[game:a|sector:1,1]]"
      expect(covered?(text, "[[game:a|sector:1,1]]")).to be false
    end

    it "marks a reference that sits past the start of an indented code line" do
      text = "    some code then [[game:a|sector:1,1]] and more"
      expect(covered?(text, "[[game:a|sector:1,1]]")).to be true
    end

    it "marks a reference inside a code span after multibyte characters" do
      text = "👨‍👩‍👧 Zoë `[[game:a|sector:1,1]]` [[game:b|sector:1,1]]"
      expect(covered?(text, "[[game:a|sector:1,1]]")).to be true
      expect(covered?(text, "[[game:b|sector:1,1]]")).to be false
    end

    # Browsers submit a textarea with \r\n line endings.
    it "finds code in a post with Windows line endings" do
      text = "intro\r\n\r\n```\r\n[[game:a|sector:1,1]]\r\n```\r\nsee `[[game:b|sector:1,1]]` [[game:c|sector:1,1]]"
      expect(covered?(text, "[[game:a|sector:1,1]]")).to be true
      expect(covered?(text, "[[game:b|sector:1,1]]")).to be true
      expect(covered?(text, "[[game:c|sector:1,1]]")).to be false
    end

    # CommonMark also ends a line at a lone \r, so line numbers must count it.
    it "finds code in a post with lone carriage-return line endings" do
      text = "intro\r\r    [[game:a|sector:1,1]]\r\rafter [[game:b|sector:1,1]]"
      expect(covered?(text, "[[game:a|sector:1,1]]")).to be true
      expect(covered?(text, "[[game:b|sector:1,1]]")).to be false
    end
  end
end
