require "rails_helper"
require "open3"

# The play page works out command help in the browser
# (app/javascript/command_line_help.js), and the server can work out the same
# thing (EmpireCommands::CommandHelp). This runs both over the same long list
# of lines, from sensible to line noise, in both standings, and fails on any
# line where they differ. It needs Node on the PATH, as CI's runners have.
RSpec.describe EmpireCommands::CommandHelp do
  MODULE_PATH = Rails.root.join("app/javascript/command_line_help.js")
  RUNNER_PATH = Rails.root.join("spec/support/javascript/command_line_help_runner.mjs")

  SENSIBLE = [
    "", " ", "   ", "m", "mo", "mov", "move", "move ", "move c", "move c ", "move c 10",
    "move c 10 ", "move c 10 0,0", "move c 10 0,0 ", "move c 10 0,0 yujh", "move c 10 0,0 yujh ",
    "move c 10 0,0 2,0", "move m 5 -2,0 jjh", "mov c 1 1,1 h", "MOVE C 10 0,0 YJ",
    "des", "des ", "des 0,0", "des 0,0 ", "des 0,0 j", "des 0,0 j ", "designate #1 m", "desi # ?des=- +",
    "expl m 0,0 1 ", "expl m 0,0  1 ", "expl c 0,0 10 jh", "explore m 28,-16 16 jh",
    "attack -31,15 ", "att 2,0 10", "nav 1 yy", "navigate 1/2/3 jjh", "nav a 0,0",
    "dist 0,0 2,0", "distribute #1 .", "thr c 0,0 100", "threshold f # 50",
    "declare war \"New Sylvania\"", "declare war \"New Syl", "decl all Freedonia",
    "tele Freedonia", "telegram \"New Sylvania\"", "info", "info move", "help", "help des",
    "Info Move", "inform", "br", "break", "map", "map #", "bmap -5:5,-5:5", "cen #", "census *",
    "comm #", "reso #", "rea", "read", "nat", "nation", "rep *", "budget", "bud", "upd", "update",
    "build s 0,0 fb", "bu s 0,0 frg", "enlist 0,0 -5", "enli 0,0 5", "demob 0,0 -10", "sell f 0,0 -5",
    "load c 1 10", "load c 1 -10", "unload c 1 -1", "tend f 1 -3 2", "lload c a 5",
    "show sect build", "show ship build", "sho land stats", "bestpath 0,0 -2:0,0:2",
    "path 0,0", "route c 0,0", "level #", "starv", "neweff #", "mine #", "lmine 1",
    "fire sect 0,0 2,0", "fire ship 1 2,0", "shoot c 0,0 10", "shoot u 0,0 1",
    "x", "xd", "xdump sect *", "v", "ve", "version", "q", "qu", "quit", "bye", "zdone", "zd y",
    "power", "pow new", "rel", "relations", "cou *", "count", "players", "lost", "news", "new", "ne",
    "move c 10 0,0 yujh extra words here", "move c 10 0,0 yujh ?civ>10",
    "move c 1.5 0,0 j", "move c -1 0,0 j", "move c 10 1,0 j", "move c 10 1 j", "move c 10 0, j",
    "move c 10 ,0 j", "move c 10 -0,-0 j", "move c 10 99999999999999999999,1 j",
    "move c 10 99999999999999999999,99999999999999999999 j", "move x 10 0,0 j", "move civ 10 0,0 j",
    "move C 10 0,0 j", "move c ten 0,0 j", "move c 10 0,0 y1", "move c 10 0,0 ſ", "move c 10 0,0 K",
    "move c 10 0,0 yu jn", "move \"c\" 10 0,0", "move \"c 10", "move c\"10\" 0,0", "\"move\" c 10",
    "\"\"", "\" \"", "move \"\" 10", "move c  10   0,0  ", "\tmove\tc\t10", "move c 10",
    " move c 10 0,0 ", "\0move c", "move c 10\0", "　move", "move c",
    "decl war \"New \"Sylvania\"", "decl war \"\"\"", "tele \"a\" \"b\" c",
    "a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l", "n", "o", "p", "r", "s", "t", "u", "w", "y", "z",
    "?", "!", "#", "*", "-", ".", "..", "...", "/", ">", "|", "<", "&", ";", ",", "0", "0,0", "-1", "1.5",
    "move >file", "move | cat", "map > out", "de", "dem", "deme", "désigner", "ДВИЖ", "ΣΑΣ", "İnfo",
    "💥", "move 💥 10", "move c 10 💥", "move c 10 0,0 💥", "😀😀😀 😀", "\u{1F600}mov",
    "move c 10 0,0 y" + "j" * 200, "x" * 300, "move " + "c " * 100, "tele " + "\"x y\" " * 20
  ].freeze

  # Every prefix of every command name, alone and followed by a space: the
  # cases that decide between exact, ambiguous and no match.
  def self.prefixes
    CommandHelpCatalog.current[:commands].flat_map do |command|
      name = command[:name]
      (1..name.length).flat_map { |n| [ name[0, n], "#{name[0, n]} " ] }
    end.uniq
  end

  # Each command followed by words that fit, and don't fit, each kind of
  # argument, so the checks and the marks run on every form.
  def self.with_arguments
    words = [ "0,0", "1,0", "0,", "-2", "10", "-10", "1.5", "c", "x", "yujh", "h", "#", "*", "\"a b\"", "?x" ]
    CommandHelpCatalog.current[:commands].flat_map do |command|
      count = command[:arguments].size + 1
      words.each_slice(3).map { |slice| ([ command[:name] ] + slice.cycle.first(count)).join(" ") } +
        words.each_slice(3).map { |slice| ([ command[:name] ] + slice.cycle.first(count)).join(" ") + " " }
    end
  end

  # Line noise from a fixed seed, so a failure can be reproduced.
  def self.noise
    random = Random.new(90)
    alphabet = ("a".."z").to_a + ("A".."Z").to_a + ("0".."9").to_a +
               [ " ", " ", " ", "\t", "\"", "\"", ",", "-", ".", "?", "#", "*", "/", ":", " ", "é", "\0", "💥" ]
    Array.new(1500) { Array.new(random.rand(1..24)) { alphabet[random.rand(alphabet.size)] }.join }
  end

  # R-132
  it "gives the same help as the browser's copy for every line, in sanctuary and out" do
    catalog = CommandHelpCatalog.current
    lines = (SENSIBLE + self.class.prefixes + self.class.with_arguments + self.class.noise).uniq
    cases = lines.flat_map { |line| [ { line: line, sanctuary: true }, { line: line, sanctuary: false } ] }

    answers = Dir.mktmpdir do |dir|
      copy = File.join(dir, "command_line_help.mjs")
      FileUtils.cp(MODULE_PATH, copy)
      stdout, stderr, status = Open3.capture3("node", RUNNER_PATH.to_s, copy,
                                              stdin_data: { catalog: catalog, cases: cases }.to_json)
      raise "node failed: #{stderr}" unless status.success?

      JSON.parse(stdout)
    end

    differences = cases.zip(answers).filter_map do |kase, browser|
      server = JSON.parse(described_class.payload(kase[:line], catalog: catalog, sanctuary: kase[:sanctuary]).to_json)
      { line: kase[:line], sanctuary: kase[:sanctuary], server: server, browser: browser } unless server == browser
    end

    expect(cases.size).to be > 5000
    expect(differences.first(5)).to eq([]), "#{differences.size} lines differ; the first few are shown"
  end
end
