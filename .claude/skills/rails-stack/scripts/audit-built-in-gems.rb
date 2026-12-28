#!/usr/bin/env ruby
# Lists published vulnerabilities in the running Ruby and in the gems built into
# it (psych, json, openssl and so on) that Gemfile.lock doesn't override, and in
# the Bundler version Gemfile.lock names. bundler-audit reports none of these.
#
#   bundle exec ruby .claude/skills/rails-stack/scripts/audit-built-in-gems.rb
#
# Uses the advisory database bundler-audit downloads; run
# `bin/bundler-audit check --update` first. For Bundler it also asks GitHub, with
# `gh`, for the notices in Bundler's own repository, which that database can lack.
# Skips advisories on the ignore list in config/bundler-audit.yml. Exits 1 if it
# finds anything, 2 if it can't check.

require "bundler"
require "bundler/audit/configuration"
require "bundler/audit/database"
require "json"
require "open3"

BUNDLER_NOTICES = "repos/ruby/rubygems/security-advisories?state=published&per_page=100"

# A range this can't read counts as affected, so that a person looks at it.
def in_range?(version, range)
  Gem::Requirement.new(range.to_s.split(",").map(&:strip)).satisfied_by?(version)
rescue Gem::Requirement::BadRequirementError
  true
end

unless Bundler::Audit::Database.exists?
  warn "No advisory database. Run: bin/bundler-audit check --update"
  exit 2
end

config = "config/bundler-audit.yml"
ignored = File.exist?(config) ? Bundler::Audit::Configuration.load(config).ignore : []
database = Bundler::Audit::Database.new
locked = Bundler.locked_gems.specs.map(&:name)
bundler = Gem::Version.create(Bundler.locked_gems.bundler_version || Bundler::VERSION)

built_in = Dir[File.join(Gem.default_specifications_dir, "*.gemspec")].filter_map { |path| Gem::Specification.load(path) }
found = built_in.reject { |gem| locked.include?(gem.name) }.flat_map do |gem|
  version, source = gem.name == "bundler" ? [ bundler, "in Gemfile.lock" ] : [ gem.version, "built into Ruby #{RUBY_VERSION}" ]
  database.advisories_for(gem.name).select { |advisory| advisory.vulnerable?(version) }
    .map { |advisory| [ "#{gem.name} #{version} (#{source})", advisory ] }
end

found += Dir[File.join(database.path, "rubies", "ruby", "*.yml")]
  .map { |path| Bundler::Audit::Advisory.load(path) }
  .select { |advisory| advisory.vulnerable?(Gem::Version.new(RUBY_VERSION)) }
  .map { |advisory| [ "Ruby #{RUBY_VERSION} itself", advisory ] }

found.reject! { |_, advisory| advisory.identifiers.any? { |id| ignored.include?(id) } }

found.each do |name, advisory|
  puts name, "  #{advisory.identifiers.join(", ")}: #{advisory.title}",
    "  fixed in: #{advisory.patched_versions.join(" or ")}", "  #{advisory.url}"
end

json, error, status = begin
  Open3.capture3("gh", "api", BUNDLER_NOTICES)
rescue Errno::ENOENT
  [ "", "gh is not installed" ]
end
checked = status&.success?
warn "Couldn't check Bundler's own notices: #{error.strip}" unless checked

reported = found.flat_map { |_, advisory| advisory.identifiers }
notices = (checked ? JSON.parse(json) : []).reject { |notice| ([ notice["ghsa_id"], notice["cve_id"] ] & (ignored.to_a + reported)).any? }
affected = notices.filter_map do |notice|
  match = notice["vulnerabilities"].find { |v| v.dig("package", "name") == "bundler" && in_range?(bundler, v["vulnerable_version_range"]) }
  [ notice, match["patched_versions"] ] if match
end

affected.each do |notice, patched|
  puts "bundler #{bundler} (in Gemfile.lock)", "  #{notice["ghsa_id"]}: #{notice["summary"]}",
    "  fixed in: #{patched}", "  #{notice["html_url"]}"
end

exit 1 if found.any? || affected.any?
exit 2 unless checked
puts "No vulnerabilities found in Ruby #{RUBY_VERSION}, its built-in gems, or Bundler #{bundler}"
