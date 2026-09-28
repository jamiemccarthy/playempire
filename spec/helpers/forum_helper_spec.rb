require "rails_helper"

# The forum markdown renderer's code-region detection (AE3): which parts of a
# post CommonMark will render as code, so game-reference tags there stay as the
# poster's literal text rather than becoming an embed.
RSpec.describe ForumHelper, type: :helper do
  describe ".markdown_code_ranges" do
    # Whether the first occurrence of `needle` in `text` sits in a code range.
    def covered?(text, needle)
      start = text.index(needle)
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
  end
end
