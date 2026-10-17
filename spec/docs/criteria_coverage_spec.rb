# frozen_string_literal: true

# Keeps docs/CRITERIA.md and the specs pointing at each other (D-52). A spec
# that checks a criterion carries a comment naming it, alone on its line,
# directly above the `describe`, `context` or `it` it labels:
#
#   # R-24
#   describe "claiming a country" do
#
# Reads only files in the repo, so it needs neither Rails nor a database.
RSpec.describe "docs/CRITERIA.md coverage" do
  root = File.expand_path("../..", __dir__)

  instrument_forms = /\A(automated|not yet covered|retired|manual — \S.*)\z/
  label_line = /\A\s*#\s*([RUX]-\d+)\s*\z/
  # A comment that starts with an ID but carries more than the ID.
  malformed_label = /\A\s*#\s*[RUX]-\d+\b(?!\s*\z)/
  labelable = /\A\s*(RSpec\.)?(describe|context|it|specify)\b/

  # { "R-24" => "automated", ... } from every table row in CRITERIA.md. The
  # Instrument is the last cell; earlier cells may hold an escaped `\|`.
  criteria = File.readlines(File.join(root, "docs/CRITERIA.md"), chomp: true).filter_map do |line|
    next unless (id = line[/\A\| ([RUX]-\d+) \|/, 1])

    [ id, line[/\|\s*([^|]*?)\s*\|\s*\z/, 1] ]
  end.to_h

  spec_files = Dir.glob(File.join(root, "spec/**/*_spec.rb")).sort

  # [[id, "path:line"], ...] for every label comment in the specs.
  labels = []
  misplaced = []
  malformed = []
  nested = []
  spec_files.each do |path|
    relative = path.delete_prefix("#{root}/")
    lines = File.readlines(path, chomp: true)
    # Labeled blocks still open at this line, as [indent, id]. A block ends at
    # the first `end` with the same indentation as the line that opened it.
    open_blocks = []
    lines.each_with_index do |line, index|
      indent = line[/\A */].size
      open_blocks.pop if open_blocks.any? && line.strip == "end" && indent == open_blocks.last.first

      if (id = line[label_line, 1])
        labels << [ id, "#{relative}:#{index + 1}" ]
        block = lines[index + 1].to_s
        if !block.match?(labelable)
          misplaced << "#{relative}:#{index + 1}"
        elsif block.match?(/\bdo(\s*\|[^|]*\|)?\s*\z/)
          outer = open_blocks.map(&:last).uniq - [ id ]
          nested << "#{relative}:#{index + 1} (#{id} inside #{outer.join(', ')})" if outer.any?
          open_blocks << [ block[/\A */].size, id ]
        end
      elsif line.match?(malformed_label)
        malformed << "#{relative}:#{index + 1}"
      end
    end
  end

  it "finds the criteria and the specs" do
    expect(criteria.size).to be > 50
    expect(spec_files.size).to be > 50
  end

  it "gives every criterion one of the four Instrument forms" do
    bad = criteria.reject { |_id, instrument| instrument.match?(instrument_forms) }
    expect(bad).to be_empty,
      "Instrument must be automated, not yet covered, retired, or manual — <what to check>:\n" +
      bad.map { |id, instrument| "  #{id}: #{instrument}" }.join("\n")
  end

  it "names every automated criterion in at least one spec" do
    named = labels.map(&:first).uniq
    missing = criteria.select { |id, instrument| instrument == "automated" && !named.include?(id) }.keys
    expect(missing).to be_empty,
      "automated in docs/CRITERIA.md, but no spec carries the comment: #{missing.join(', ')}"
  end

  it "names only criteria that exist and are automated" do
    stray = labels.reject { |id, _where| criteria[id] == "automated" }
    expect(stray).to be_empty,
      "these labels name a criterion that is missing or not automated:\n" +
      stray.map { |id, where| "  #{where}: #{id} (#{criteria[id] || 'no such row'})" }.join("\n")
  end

  it "puts each label alone on its line, directly above a describe, context or it" do
    expect(malformed + misplaced).to be_empty,
      "malformed (extra text after the ID): #{malformed.join(', ')}\n" \
      "misplaced (next line is not describe/context/it): #{misplaced.join(', ')}"
  end

  it "never puts a label inside a block labeled with a different criterion" do
    expect(nested).to be_empty,
      "one labeled block checks one rule; label the inner blocks separately instead:\n  #{nested.join("\n  ")}"
  end
end
