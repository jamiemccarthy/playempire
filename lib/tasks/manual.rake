namespace :manual do
  desc "Generate HTML manual pages from empserver .t source files"
  task generate: :environment do
    source_dir = ENV["EMPIRE_MANUAL_SOURCE"] || "/Users/jamie/Projects/empserver-docker/info"
    output_dir = Rails.root.join("app/views/manual/pages")

    unless Dir.exist?(source_dir)
      abort "empserver source directory not found: #{source_dir}"
    end

    upstream_commit = `git -C #{source_dir} rev-parse HEAD 2>/dev/null`.strip
    if upstream_commit.empty?
      abort "Could not determine upstream git commit in #{source_dir}"
    end

    generated_at = `git -C #{source_dir} log -1 --format=%cI #{upstream_commit}`.strip

    t_files = Dir.glob(File.join(source_dir, "*.t")).sort

    puts "Parsing #{t_files.length} .t files from #{source_dir}..."

    # First pass: collect all page names (lowercased) for cross-link filtering.
    all_topics = []
    pages = []
    t_files.each do |path|
      filename = File.basename(path)
      page = EmpireManual::Parser.parse(File.read(path), filename:)
      all_topics << page.name&.downcase
      pages << [ path, page ]
    end
    known_topics = all_topics.compact

    # Second pass: re-parse with known topics so cross-links only target
    # pages that actually exist.
    pages = pages.map do |path, _first_pass|
      filename = File.basename(path)
      page = EmpireManual::Parser.parse(File.read(path), filename:, known_topics:)
      [ filename, page ]
    end

    # Clear old output so deleted source files don't leave stale pages.
    old_files = Dir.glob(File.join(output_dir, "*.html.erb"))
    old_files.each { |f| File.delete(f) }

    FileUtils.mkdir_p(output_dir)

    removals = load_removals

    pages.each do |filename, page|
      page_name = page.name&.downcase || filename.sub(/\.t$/, "")
      output_path = File.join(output_dir, "#{page_name}.html.erb")

      front_matter = {
        "name"           => page.name,
        "klass"          => page.klass,
        "title"          => page.title,
        "level"          => page.level,
        "summary"        => page.summary,
        "synopsis"       => page.synopsis,
        "see_also"       => page.see_also,
        "upstream_commit" => upstream_commit,
        "generated_at"   => generated_at
      }

      yaml = YAML.dump(front_matter)
      comment = "<!-- Generated from empserver .t sources. Do not edit. " \
                "Run `bin/rails manual:generate` to regenerate. -->"

      content = "#{yaml}---\n#{comment}\n#{apply_removals(page.body, removals)}\n"

      File.write(output_path, content)
    end

    # LICENSE file
    license_path = File.join(output_dir, "LICENSE")
    File.write(license_path, "These pages are derived from the Wolfpack Empire manual, which is GPLv3-or-later.\n")

    puts "Generated #{pages.length} pages in #{output_dir}"
    puts "Upstream commit: #{upstream_commit}"
  end

  # Loads the list of text removals from config/empire/manual_removals.yml.
  # Each entry has a description and a regex pattern. Returns an array of
  # Regexp objects, or an empty array if the file doesn't exist.
  def load_removals
    path = Rails.root.join("config/empire/manual_removals.yml")
    return [] unless File.exist?(path)

    YAML.load_file(path).map do |entry|
      Regexp.new(entry["pattern"], Regexp::MULTILINE)
    end
  end

  # Applies each removal regex to the body text, replacing matches with
  # an empty string. Logs what was removed so the conversion output shows
  # which pages had text excised.
  def apply_removals(body, removals)
    return body if removals.empty?

    result = body
    removals.each do |regex|
      if regex.match?(result)
        result = result.gsub(regex, "")
      end
    end
    result
  end
end
