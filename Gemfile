source "https://rubygems.org", cooldown: 3

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 8.1.3"
# Rails needs json 2.x but does not say so in its gemspec, so bundler will
# happily resolve json 3 and break the app. Two call sites pass parse options
# the way json 2 accepted and json 3 rejects: `ActiveSupport::JSON.decode`
# passes them positionally, and `ActiveRecord::Coders::JSON#load` passes an
# `escape:` option that only applies to generating. Every signed cookie and
# every jsonb column read goes through the first one, so the app fails on
# essentially every request. Both are fixed on rails' 8-1-stable branch and
# ship in 8.1.4 (unreleased as of 2026-09-13; check the rails 8-1-stable
# CHANGELOGs). Drop this pin once the rails pin above is >= 8.1.4.
gem "json", "~> 2.3"
# The modern asset pipeline for Rails [https://github.com/rails/propshaft]
gem "propshaft"
# Use postgresql as the database for Active Record
gem "pg", "~> 1.1"
# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"
# Use JavaScript with ESM import maps [https://github.com/rails/importmap-rails]
gem "importmap-rails"
# Hotwire's SPA-like page accelerator [https://turbo.hotwired.dev]
gem "turbo-rails"
# Hotwire's modest JavaScript framework [https://stimulus.hotwired.dev]
gem "stimulus-rails"
# Use Dart SASS [https://github.com/rails/dartsass-rails]
gem "dartsass-rails"
# Build JSON APIs with ease [https://github.com/rails/jbuilder]
gem "jbuilder"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
gem "bcrypt", "~> 3.1.7"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[ windows jruby ]

# Use the database-backed adapters for Rails.cache, Active Job, and Action Cable
gem "solid_cache"
gem "solid_queue"
gem "solid_cable"

# Web UI for inspecting and retrying Solid Queue jobs [https://github.com/rails/mission_control-jobs]
gem "mission_control-jobs"

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

# Deploy this application anywhere as a Docker container [https://kamal-deploy.org]
gem "kamal", require: false

# Add HTTP asset caching/compression and X-Sendfile acceleration to Puma [https://github.com/basecamp/thruster/]
gem "thruster", require: false

# Use Active Storage variants [https://guides.rubyonrails.org/active_storage_overview.html#transforming-images]
gem "image_processing", "~> 2.0"

# CommonMark to HTML for the message board.
gem "commonmarker"
# Explicit: image_processing 2.x makes ruby-vips a soft dep, and Rails 8.1's
# default `variant_processor = :vips` only kicks in if it's loadable.
# Pinning here so a future image_processing bump doesn't silently break image
# variants in dev. Needs libvips at the OS level (Dockerfile installs it;
# macOS dev: `brew install vips`; CI installs it in `.github/workflows/ci.yml`).
gem "ruby-vips"

# Feature flags
gem "flipper"
gem "flipper-active_record"
gem "flipper-ui"

# Error tracking
gem "sentry-ruby"
gem "sentry-rails"

# AI stack — deliberately empty. Which client a project wants depends on whether
# it talks to one provider or several, and the Ruby LLM ecosystem moved a lot in
# 2025–26. See the rails-stack skill, references/gem-shortlist.md § AI and LLM
# clients, for the current options and how to route them through AI Gateway.

# Security & Performance
gem "rack-attack"
gem "rotp"
gem "rack-protection"
gem "recaptcha"
gem "rails-pg-extras"
gem "refrigerator"

# Active Storage backend for Cloudflare R2. require: false because Active
# Storage loads it on demand — eager-loading only slows boot.
gem "aws-sdk-s3", require: false

# others
gem "ahoy_matey"
gem "pagy"
# No email gem: Brevo is SMTP, and Action Mailer talks SMTP natively through
# the mail gem that Rails already depends on.
gem "rails_semantic_logger"
gem "strong_migrations"

group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"

  # Audits gems for known security defects (use config/bundler-audit.yml to ignore issues)
  gem "bundler-audit", require: false

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem "brakeman", require: false

  # Omakase Ruby styling [https://github.com/rails/rubocop-rails-omakase/]
  gem "rubocop-rails-omakase", require: false

  # RSpec for testing [https://rspec.info/]
  gem "rspec-rails"
  gem "factory_bot_rails"

  gem "binding_of_caller", "~> 2.0"
  gem "bullet"
  gem "dotenv-rails"
  gem "faker"
end

group :development do
  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem "web-console"
  gem "pry-rails"
  gem "letter_opener"
  gem "pghero"

  gem "better_errors"
  gem "seed_dump"
  gem "foreman", "~> 0.90"

  # Checks that DB constraints and model validations agree [https://github.com/djezzzl/database_consistency]
  gem "database_consistency", require: false

  gem "ruby-lsp", require: false
  gem "ruby-lsp-rails", require: false
end

group :test do
  # Use system testing [https://guides.rubyonrails.org/testing.html#system-testing]
  gem "capybara"
  gem "selenium-webdriver"
  gem "email_spec"
  gem "simplecov"
  gem "super_diff"
  gem "webmock"
end
