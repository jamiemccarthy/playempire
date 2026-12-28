#!/usr/bin/env ruby
# Lists published vulnerabilities in the running Ruby and in the gems built into
# it (psych, json, openssl and so on) that Gemfile.lock doesn't override.
# bundler-audit reads only Gemfile.lock, so it reports none of these.
#
#   bundle exec ruby .claude/skills/rails-stack/scripts/audit-built-in-gems.rb
#
# Uses the advisory database bundler-audit downloads; run
# `bin/bundler-audit check --update` first. Skips advisories on the ignore list
# in config/bundler-audit.yml. Exits 1 if it finds anything, 2 if it can't check.

require "bundler"
require "bundler/audit/configuration"
require "bundler/audit/database"

unless Bundler::Audit::Database.exists?
  warn "No advisory database. Run: bin/bundler-audit check --update"
  exit 2
end

config = "config/bundler-audit.yml"
ignored = File.exist?(config) ? Bundler::Audit::Configuration.load(config).ignore : []
database = Bundler::Audit::Database.new
locked = Bundler.locked_gems.specs.map(&:name)

built_in = Dir[File.join(Gem.default_specifications_dir, "*.gemspec")].filter_map { |path| Gem::Specification.load(path) }
found = built_in.reject { |gem| locked.include?(gem.name) }.flat_map do |gem|
  version = gem.name == "bundler" ? Gem::Version.new(Bundler::VERSION) : gem.version
  database.advisories_for(gem.name).select { |advisory| advisory.vulnerable?(version) }
    .map { |advisory| [ "#{gem.name} #{version} (built into Ruby #{RUBY_VERSION})", advisory ] }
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
puts "No vulnerabilities found in Ruby #{RUBY_VERSION} or its built-in gems" if found.empty?
exit(found.empty? ? 0 : 1)
