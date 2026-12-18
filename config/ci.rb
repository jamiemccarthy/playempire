# Run using bin/ci

CI.run do
  step "Setup", "bin/setup --skip-server"

  step "Style: Ruby", "bin/rubocop"
  step "Style: Skills and CLAUDE.md", "bin/check-skills"

  step "Security: Gem audit", "bin/bundler-audit"
  step "Security: Importmap vulnerability audit", "bin/importmap audit"
  step "Security: Brakeman code analysis", "bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error"
  step "Tests: RSpec", "bundle exec rspec --exclude-pattern 'spec/system/**/*_spec.rb'"
  step "Tests: Seeds", "env RAILS_ENV=test bin/rails db:seed:replant"
  # Specs expect empty tables; empty them again so the next spec run doesn't hit the seeded rows.
  step "Tests: Clear seeded rows", "env RAILS_ENV=test bin/rails db:truncate_all"
  step "Schema: database_consistency", "env RAILS_ENV=test bundle exec database_consistency -c .database_consistency.todo.yml"

  # Optional: Run system tests
  # step "Tests: System", "bundle exec rspec spec/system"

  # Optional: set a green GitHub commit status to unblock PR merge.
  # Requires the `gh` CLI and `gh extension install basecamp/gh-signoff`.
  # if success?
  #   step "Signoff: All systems go. Ready for merge and deploy.", "gh signoff"
  # else
  #   failure "Signoff: CI failed. Do not merge or deploy.", "Fix the issues and try again."
  # end
end
