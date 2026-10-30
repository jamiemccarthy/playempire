require "rails_helper"

RSpec.describe EmpireHelper, type: :helper do
  def linked(html)
    Capybara.string(html.to_s).all("button.pe-transcript__coord").map { |b| [ b[:"data-coordinate-x"], b[:"data-coordinate-y"], b.text ] }
  end

  def batch(*texts)
    { kind: "batch", lines: texts.map { |t| { runs: [ { text: t } ] } } }
  end

  # R-93
  describe "linking sector coordinates in Empire's output" do
    it "links a coordinate in a batch line" do
      html = helper.empire_output(batch("Sector 12,-4 is yours"))

      expect(linked(html)).to eq([ [ "12", "-4", "12,-4" ] ])
      expect(Capybara.string(html).find(".pe-transcript__line").text).to eq("Sector 12,-4 is yours")
    end

    it "links negative coordinates, and a coordinate before sentence punctuation" do
      expect(linked(helper.empire_output(batch("-3,-1 and (2,0), then -2,2.")))).to eq(
        [ [ "-3", "-1", "-3,-1" ], [ "2", "0", "2,0" ], [ "-2", "2", "-2,2" ] ]
      )
    end

    it "links coordinates in a message line and in restored scrollback" do
      message = helper.empire_output({ kind: "flash", text: "Fleet sighted at 4,2" })
      restored = helper.empire_scrollback("Fleet at 4,2\nnothing here\n")

      expect(linked(message)).to eq([ [ "4", "2", "4,2" ] ])
      expect(linked(restored)).to eq([ [ "4", "2", "4,2" ] ])
    end

    it "does not link inside the player's echoed command" do
      expect(linked(helper.empire_output({ kind: "echo", text: "move c 2,0 5" }))).to eq([])
      expect(linked(helper.empire_scrollback("> move c 2,0 5\n"))).to eq([])
    end

    it "does not link a range" do
      expect(linked(helper.empire_output(batch("Map -5:5,-3:3", "5,-3:3", "-5:5,3")))).to eq([])
    end

    it "does not link part of a longer run of numbers" do
      expect(linked(helper.empire_output(batch("1,2,3,4", "10,2,-4", "1.5,2", "3,2.5", "ab1,1", "1,1x")))).to eq([])
    end

    it "does not link a pair whose x + y is odd" do
      expect(linked(helper.empire_output(batch("1,2", "-3,2")))).to eq([])
    end

    it "escapes HTML in Empire's text next to a coordinate" do
      html = helper.empire_output(batch("<script>alert(1)</script> 2,0 <b>"))

      expect(html).not_to include("<script>")
      expect(html).not_to include("<b>")
      expect(html).to include("&lt;script&gt;")
      expect(linked(html)).to eq([ [ "2", "0", "2,0" ] ])
    end

    it "escapes HTML in restored scrollback and message lines" do
      expect(helper.empire_scrollback("<img src=x> 2,0\n")).not_to include("<img")
      expect(helper.empire_output({ kind: "inform", text: "<img src=x> 2,0" })).not_to include("<img")
    end

    it "keeps highlighted runs, including a coordinate inside one" do
      html = helper.empire_runs([ { text: "mine " }, { text: "2,0", highlight: true }, { text: " here" } ])
      doc = Capybara.string(html)

      expect(doc).to have_css("em.pe-transcript__own button.pe-transcript__coord", text: "2,0")
      expect(doc.text).to eq("mine 2,0 here")
    end
  end
end

RSpec.describe EmpireHelper, "transcript links", type: :helper do
  def links(html) = Capybara.string(html.to_s).all("button.pe-transcript__link").map { |b| [ b.text, b[:"data-action"] ] }

  def batch(text) = { kind: "batch", lines: [ { runs: [ { text: text } ] } ] }

  # R-120
  it "links each wording of Empire's new-telegram notice to read, and nothing else" do
    expect(links(helper.empire_output(batch("You have a new telegram waiting ...")))).to eq([ [ "new telegram", "command#prefill" ] ])
    expect(links(helper.empire_output(batch("You have two new telegrams waiting ...")))).to eq([ [ "new telegrams", "command#prefill" ] ])
    expect(links(helper.empire_output({ kind: "inform", text: "[new tele]" }))).to eq([ [ "new tele", "command#prefill" ] ])
    expect(links(helper.empire_output({ kind: "inform", text: "[3 new teles]" }))).to eq([ [ "3 new teles", "command#prefill" ] ])
    expect(links(helper.empire_scrollback("You have a new telegram waiting ...\n"))).to eq([ [ "new telegram", "command#prefill" ] ])
    expect(links(helper.empire_output(batch("a new telegram arrived")))).to eq([])
  end

  # R-120
  it "links the Messages pane, and keeps linking coordinates on the same line" do
    html = helper.empire_output(batch("Messages pane, and sector 2,0"))

    expect(links(html)).to eq([ [ "Messages pane", "command#openMessages" ] ])
    expect(Capybara.string(html)).to have_css("button.pe-transcript__coord", text: "2,0")
    expect(Capybara.string(html).text).to eq("Messages pane, and sector 2,0")
  end
end

RSpec.describe EmpireHelper, "alert marker", type: :helper do
  def marked(html) = Nokogiri::HTML.fragment(html).css("[data-alert]").map { |node| node["data-alert"] }

  # R-94
  it "marks a flash and an inform, and nothing else, as an alert" do
    expect(marked(helper.empire_output({ kind: "flash", text: "x" }))).to eq([ "flash" ])
    expect(marked(helper.empire_output({ kind: "inform", text: "x" }))).to eq([ "inform" ])
    expect(marked(helper.empire_output({ kind: "echo", text: "x" }))).to eq([])
    expect(marked(helper.empire_output({ kind: "batch", lines: [ { runs: [ { text: "x" } ] } ] }))).to eq([])
    expect(marked(helper.empire_scrollback("a flash line\n"))).to eq([])
  end
end

RSpec.describe EmpireHelper, "transcript contents", type: :helper do
  # D-61: only Empire's text and the player's own side of the conversation.
  it "renders no transcript line for a kind the app writes itself" do
    %w[hint turn refused].each do |kind|
      expect(helper.empire_output({ kind: kind, text: "app text" })).to be_blank
    end
  end

  it "restores a saved line starting with the old hint mark or turn divider as plain text" do
    doc = Capybara.string(helper.empire_scrollback("── Turn 42 ──\n"))
    expect(doc).to have_css("div.pe-transcript__line", count: 1)
    expect(doc).to have_no_css(".pe-transcript__line--turn")
  end
end
