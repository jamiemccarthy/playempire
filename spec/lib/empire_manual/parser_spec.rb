require "rails_helper"

require_relative "../../../lib/empire_manual/parser"

RSpec.describe EmpireManual::Parser do
  def parse(text, filename: "test.t", known_topics: nil)
    described_class.parse(text, filename:, known_topics:)
  end

  describe "a minimal file with only metadata markers" do
    let(:text) do
      <<~'T'
        .TH Command ATTACK
        .NA attack "Send troops next door"
        .LV Basic
        .SA "Attacking, Combat"
      T
    end

    it "extracts the class, name, summary, level, and see-also" do
      page = parse(text)

      expect(page.klass).to eq("Command")
      expect(page.name).to eq("attack")
      expect(page.summary).to eq("Send troops next door")
      expect(page.level).to eq("Basic")
      expect(page.see_also).to eq([ "Attacking", "Combat" ])
    end

    it "produces an empty body" do
      page = parse(text)
      expect(page.body).to eq("")
    end
  end

  describe "a file with .SY synopsis" do
    it "extracts the quoted synopsis" do
      page = parse(<<~'T')
        .TH Command MOVE
        .NA move "Transport ore"
        .LV Basic
        .SY "juggle <BALLS> [HANDS|FEET]"
        .SA "explore"
      T

      expect(page.synopsis).to eq("juggle <BALLS> [HANDS|FEET]")
    end

    it "extracts an unquoted synopsis" do
      page = parse(<<~'T')
        .TH Command LIST
        .NA list "List things"
        .LV Basic
        .SY list
        .SA ""
      T

      expect(page.synopsis).to eq("list")
    end

    it "handles a missing synopsis gracefully" do
      page = parse(<<~'T')
        .TH Command ATTACK
        .NA attack "Send troops next door"
        .LV Basic
        .SA "Attacking"
      T

      expect(page.synopsis).to be_nil
    end
  end

  describe ".TH title extraction" do
    it "handles a single-word title" do
      page = parse(<<~'T')
        .TH Command MOVE
        .NA move "Transport"
        .LV Basic
        .SA ""
      T
      expect(page.title).to eq("MOVE")
    end

    it "handles a quoted multi-word title" do
      page = parse(<<~'T')
        .TH Concept "Command Syntax"
        .NA Syntax "The syntax"
        .LV Basic
        .SA ""
      T
      expect(page.title).to eq("Command Syntax")
    end
  end

  describe "body paragraphs" do
    it "joins consecutive text lines into a paragraph" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        First line of the paragraph.
        Second line of the same paragraph.
        .s1
        Second paragraph here.
        .SA ""
      T

      expect(page.body).to eq("<p>First line of the paragraph. Second line of the same paragraph.</p>\n<p>Second paragraph here.</p>")
    end

    it "uses .sp as a paragraph break" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        Paragraph one.
        .sp
        Paragraph two.
        .SA ""
      T

      expect(page.body).to include("<p>Paragraph one.</p>")
      expect(page.body).to include("<p>Paragraph two.</p>")
    end
  end

  describe ".NF / .FI preformatted blocks" do
    it "wraps the content in a <pre> tag" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        Intro text.
        .NF
        c       civilians
        m       military
        .FI
        .SA ""
      T

      expect(page.body).to include("<pre>c       civilians\nm       military</pre>")
    end

    it "handles lowercase .nf / .fi" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        .nf
        indented content
        .fi
        .SA ""
      T

      expect(page.body).to include("<pre>indented content</pre>")
    end

    it "preserves blank lines inside the block" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        .NF
        line one

        line three
        .FI
        .SA ""
      T

      expect(page.body).to include("<pre>line one\n\nline three</pre>")
    end

    it "treats .sp inside .NF as a blank line" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        .NF
        line one
        .sp
        line three
        .FI
        .SA ""
      T

      expect(page.body).to include("<pre>line one\n\nline three</pre>")
    end
  end

  describe ".L headings" do
    it "converts a quoted heading to <h2>" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        .L "Military control"
        Body text.
        .SA ""
      T

      expect(page.body).to include("<h2>Military control</h2>")
    end

    it "converts an unquoted heading to <h2>" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        .L Mobility
        Body text.
        .SA ""
      T

      expect(page.body).to include("<h2>Mobility</h2>")
    end
  end

  describe ".EX examples" do
    it "wraps the example in <pre><code>" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        .EX move m 2,0 20 jjjh
        .SA ""
      T

      expect(page.body).to include("<pre><code>move m 2,0 20 jjjh</code></pre>")
    end

    it "handles a quoted example" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        .EX "accept 7"
        .SA ""
      T

      expect(page.body).to include("<pre><code>accept 7</code></pre>")
    end

    it "skips an empty .EX" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        Before example.
        .EX
        After example.
        .SA ""
      T

      expect(page.body).to include("<p>Before example.</p>")
      expect(page.body).to include("<p>After example.</p>")
      expect(page.body).not_to include("<pre><code></code></pre>")
    end
  end

  describe ".ce centered blocks" do
    it "centers the next N lines as preformatted" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        .ce 3
        Line one
        Line two
        Line three
        After block.
        .SA ""
      T

      expect(page.body).to include("<pre>Line one\nLine two\nLine three</pre>")
      expect(page.body).to include("<p>After block.</p>")
    end

    it "defaults to 1 line when no count is given" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        .ce
        Centered line
        Not centered
        .SA ""
      T

      expect(page.body).to include("<pre>Centered line</pre>")
      expect(page.body).to include("<p>Not centered</p>")
    end
  end

  describe "escapes" do
    it "converts \\*Q and \\*U to smart quotes" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        The \*Qview\*U command shows the sector.
        .SA ""
      T

      expect(page.body).to include("\u201Cview\u201D")
    end

    it "converts \\*(iF and \\*(pF to <em> tags" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        Use \*(iFmore\*(pF(1) or \*(iFless\*(pF(1).
        .SA ""
      T

      expect(page.body).to include("<em>more</em>")
      expect(page.body).to include("<em>less</em>")
    end

    it "converts \\*(bF and \\*(pF to <strong> tags" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        \*(bFImportant\*(pF notice.
        .SA ""
      T

      expect(page.body).to include("<strong>Important</strong>")
    end

    it "converts \\*(fI and \\*(fP as italic aliases" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        Sends to \*(fIall\*(fP players.
        .SA ""
      T

      expect(page.body).to include("<em>all</em>")
    end

    it "converts \\e to a literal backslash" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        .NF
        \em      up-left
        .FI
        .SA ""
      T

      expect(page.body).to include("\\m      up-left")
    end

    it "processes escapes in headings" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        .L \*(fIname\*(fP
        Body.
        .SA ""
      T

      expect(page.body).to include("<h2><em>name</em></h2>")
    end

    it "processes \\& as zero-width (removed)" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        The \&'break' command works.
        .SA ""
      T

      expect(page.body).to include("<p>The &#39;break&#39; command works.</p>")
    end

    it "processes \\(dq as a double quote" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        .EX bdes 47,11 \(dq?\(dq
        .SA ""
      T

      expect(page.body).to include("bdes 47,11 &quot;?&quot;")
    end
  end

  describe "HTML escaping" do
    it "escapes <, >, & in body text" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        Use <ITEM> for items & <SECT> for sectors.
        .SA ""
      T

      expect(page.body).to include("&lt;ITEM&gt;")
      expect(page.body).to include("&amp;")
      expect(page.body).to include("&lt;SECT&gt;")
    end

    it "escapes <, > in examples" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        .EX <97.0: a -6,4>
        .SA ""
      T

      expect(page.body).to include("&lt;97.0: a -6,4&gt;")
    end

    it "escapes <, > in preformatted blocks" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        .NF
        <32.3: g 6,2>
        .FI
        .SA ""
      T

      expect(page.body).to include("&lt;32.3: g 6,2&gt;")
    end
  end

  describe "cross-links" do
    it "converts 'info <topic>' to a link" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        See info lmine for more details.
        .SA ""
      T

      expect(page.body).to include('<a href="/manual/lmine">info lmine</a>')
    end

    it "lowercases the topic in the href" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        See info Mobility for details.
        .SA ""
      T

      expect(page.body).to include('<a href="/manual/mobility">info Mobility</a>')
    end

    it "links multi-word topics with hyphens" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        See info Ship-types for details.
        .SA ""
      T

      expect(page.body).to include('<a href="/manual/ship-types">info Ship-types</a>')
    end

    it "does not link when the topic is not in known_topics" do
      page = parse(<<~'T', known_topics: [ "lmine", "mobility" ])
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        See info lmine and info unknown_topic here.
        .SA ""
      T

      expect(page.body).to include('<a href="/manual/lmine">info lmine</a>')
      expect(page.body).not_to include("info unknown_topic</a>")
      expect(page.body).to include("info unknown_topic")
    end

    it "links all topics when known_topics is nil" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        See info anything here.
        .SA ""
      T

      expect(page.body).to include('<a href="/manual/anything">info anything</a>')
    end

    it "does not create links inside preformatted blocks" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        .NF
        info lmine
        .FI
        .SA ""
      T

      expect(page.body).not_to include("<a ")
    end
  end

  describe "unknown markers" do
    it "raises an error naming the marker and file" do
      text = <<~'T'
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        .ZZ unknown marker
        .SA ""
      T

      expect { parse(text, filename: "badfile.t") }
        .to raise_error(EmpireManual::Parser::UnknownMarker, /Unknown marker '\.ZZ' in badfile\.t/)
    end
  end

  describe ".de / .ig skip blocks" do
    it "skips .de macro definitions until .." do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        .de AB
        .in 0.3i
        .ti -0.3i
        ..
        Body text.
        .SA ""
      T

      expect(page.body).to include("<p>Body text.</p>")
      expect(page.body).not_to include("in 0.3i")
    end

    it "skips .ig ignore blocks until .." do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        .ig
        This is commented out.
        .in +something
        ..
        Visible text.
        .SA ""
      T

      expect(page.body).to include("<p>Visible text.</p>")
      expect(page.body).not_to include("commented out")
    end
  end

  describe "formatting no-op markers" do
    it "ignores .in, .ti, .br, .ne without raising" do
      page = parse(<<~'T')
        .TH Command TEST
        .NA test "Testing"
        .LV Basic
        .in +.5i
        Indented text.
        .in
        .br
        .ne 2
        .ti 3
        More text.
        .SA ""
      T

      expect(page.body).to include("Indented text.")
      expect(page.body).to include("More text.")
    end
  end

  describe "metadata escape processing" do
    it "processes \\*Q/\\*U in the summary" do
      page = parse(<<~'T')
        .TH Command ARMY
        .NA army "Designate members of an \*Qarmy\*U"
        .LV Basic
        .SA ""
      T

      expect(page.summary).to eq("Designate members of an \u201Carmy\u201D")
    end

    it "strips font escapes from metadata" do
      page = parse(<<~'T')
        .TH Concept "Test"
        .NA test "Use \*(iFmore\*(pF stuff"
        .LV Basic
        .SA ""
      T

      expect(page.summary).to eq("Use more stuff")
    end
  end

  # The page EmpireFiles made from Empire's own move.t. It parses every page of
  # the manual on each run and stops at one it can't read.
  describe "a page made from the real source" do
    let(:move) { Rails.root.join("app/views/manual/pages/move.html.erb").read }

    it "has the expected metadata" do
      expect(YAML.safe_load(move[/\A---\n(.*?)\n---\n/m, 1])).to include(
        "klass" => "Command", "name" => "move", "level" => "Basic",
        "see_also" => a_collection_including("navigate", "explore", "Mobility")
      )
    end

    it "parses without raising" do
      text = File.read(fixture_path)
      expect { parse(text, filename: "move.t") }.not_to raise_error
    end

    it "extracts the expected metadata" do
      page = parse(File.read(fixture_path), filename: "move.t")

      expect(page.klass).to eq("Command")
      expect(page.name).to eq("move")
      expect(page.level).to eq("Basic")
      expect(page.synopsis).to eq("move <ITEM> <SECT> <NUMBER> <ROUTE|DESTINATION>")
      expect(page.see_also).to include("navigate", "explore", "Mobility")
    end

    it "produces body with headings and preformatted blocks" do
      page = parse(File.read(fixture_path), filename: "move.t")

      expect(page.body).to include("<h2>Military control</h2>")
      expect(page.body).to include("<h2>Mobility</h2>")
      expect(page.body).to include("<pre><code>move m 2,0 20 jjjh</code></pre>")
      expect(page.body).to include("<pre>c       civilians")
    end

    it "converts info cross-links" do
      page = parse(File.read(fixture_path), filename: "move.t")

      expect(page.body).to include('<a href="/manual/lmine">info lmine</a>')
    end
  end

  describe "parsing all real .t files" do
    let(:source_dir) { "/Users/jamie/Projects/empserver-docker/info" }

    before do
      skip "empserver source not available" unless Dir.exist?(source_dir)
    end

    it "parses every file without raising" do
      Dir.glob(File.join(source_dir, "*.t")).sort.each do |path|
        filename = File.basename(path)
        text = File.read(path)
        expect { parse(text, filename:) }
          .not_to raise_error, "Failed parsing #{filename}"
      end
    end
  end
end
