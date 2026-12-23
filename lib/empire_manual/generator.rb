# frozen_string_literal: true

require "fileutils"
require "yaml"

require_relative "parser"

module EmpireManual
  # Converts Empire's .t manual sources to the pages ManualController shows,
  # one file each: YAML front matter, then the page's HTML. A plain Ruby class
  # with no Rails dependency.
  class Generator
    COMMENT = "<!-- Generated from empserver .t sources. Do not edit. " \
              "Run `bin/rails empire_files:generate` to regenerate. -->"

    # `removals_path` lists text to leave out (config/empire/manual_removals.yml).
    def initialize(source_dir:, output_dir:, removals_path:, commit:, committed_at:)
      @source_dir = source_dir
      @output_dir = output_dir
      @removals = YAML.load_file(removals_path).map { |entry| Regexp.new(entry["pattern"], Regexp::MULTILINE) }
      @commit = commit
      @committed_at = committed_at
    end

    # Replaces every page in the output directory, and returns how many it wrote.
    def call
      FileUtils.mkdir_p(@output_dir)
      Dir.glob(File.join(@output_dir, "*.html.erb")).each { |path| File.delete(path) }

      pages.each do |filename, page|
        name = page.name&.downcase || filename.delete_suffix(".t")
        File.write(File.join(@output_dir, "#{name}.html.erb"), contents(page))
      end
      File.write(File.join(@output_dir, "LICENSE"),
                 "These pages are derived from the Wolfpack Empire manual, which is GPLv3-or-later.\n")
      pages.size
    end

    private

    # Parsed twice: the first pass finds which pages exist, so that the second
    # links only to those.
    def pages
      @pages ||= begin
        topics = parse_all(nil).filter_map { |_, page| page.name&.downcase }
        parse_all(topics)
      end
    end

    def parse_all(known_topics)
      Dir.glob(File.join(@source_dir, "*.t")).sort.map do |path|
        filename = File.basename(path)
        [ filename, Parser.parse(File.read(path, encoding: "UTF-8"), filename: filename, known_topics: known_topics) ]
      end
    end

    def contents(page)
      front_matter = {
        "name" => page.name, "klass" => page.klass, "title" => page.title, "level" => page.level,
        "summary" => page.summary, "synopsis" => page.synopsis, "see_also" => page.see_also,
        "upstream_commit" => @commit, "generated_at" => @committed_at
      }
      body = @removals.reduce(page.body) { |text, removal| text.gsub(removal, "") }
      "#{YAML.dump(front_matter)}---\n#{COMMENT}\n#{body}\n"
    end
  end
end
