require "open3"
require "fileutils"

# rspec:claude — run RSpec with full output logged for review.
#
# Usage:
#   bundle exec rake rspec:claude                                  # full suite
#   bundle exec rake rspec:claude ARGS="spec/models/foo_spec.rb"  # specific file(s)
#   bundle exec rake rspec:claude ARGS="--seed 1234"              # specific seed
#   bundle exec rake rspec:claude ARGS="--seed 1234 --bisect"     # bisect a failure
#
# Output:
#   Happy path — one line: GREEN  N examples, 0 failures  seed=XXXXX
#   Failures   — summary + failed-example list + log path
#
# Logs:
#   Full output (including backtraces) written to tmp/rspec_claude_runs/
#   with seed embedded in the filename for easy grepping.
#   Files older than 30 days are purged automatically on each run.
#   When a log file is deleted, any Capybara screenshot PNGs it references
#   are also deleted (prevents orphaned screenshots from accumulating).
#
# Coverage:
#   If you use SimpleCov, gate it on `unless ENV["NO_COVERAGE"]` in
#   spec/rails_helper.rb so this task can skip it for faster runs.

namespace :rspec do
  desc "Run RSpec and log full output to tmp/rspec_claude_runs/ (pass extra args via ARGS= env var)"
  task :claude do
    log_dir = Rails.root.join("tmp", "rspec_claude_runs")
    FileUtils.mkdir_p(log_dir)

    # Purge logs older than 30 days (this directory only — never touches anything else).
    # Also delete any Capybara screenshot PNGs referenced in those logs.
    cutoff = Time.now - 30 * 24 * 60 * 60
    Dir.glob("#{log_dir}/*.txt").each do |f|
      next unless File.mtime(f) < cutoff
      delete_log_and_screenshots(f)
    end

    extra_args = ENV.fetch("ARGS", "")
    # Always pass --order random so RSpec prints "Randomized with seed N" in its
    # output, making the seed capturable for bisect/replay.  config.order = :random
    # in spec_helper randomises the run but doesn't print the seed; the CLI flag does.
    # Skip if the caller already specified --order (e.g. ARGS="--order defined").
    order_flag = extra_args.include?("--order") ? [] : [ "--order", "random" ]
    cmd        = [ "bundle", "exec", "rspec", *order_flag, *extra_args.split ]
    started_at = Time.now

    # NO_COVERAGE=1 disables SimpleCov — faster runs, no coverage/ churn.
    # SimpleCov.start should be guarded by this flag in spec/rails_helper.rb.
    output, status = Open3.capture2e({ "NO_COVERAGE" => "1" }, *cmd)
    exit_code = status.exitstatus

    # Parse the seed RSpec chose (or was given)
    seed    = output[/Randomized with seed (\d+)/, 1] || "unknown"
    # Last summary line — e.g. "1173 examples, 0 failures, 1 pending"
    summary = output.lines.grep(/\d+ example/).last&.strip || "(no summary)"

    timestamp = started_at.strftime("%Y%m%d_%H%M%S")
    log_file  = log_dir.join("#{timestamp}_seed#{seed}.txt")

    log_file.write(<<~HEADER + output)
      # rspec:claude
      # Command : #{cmd.join(" ")}
      # Seed    : #{seed}
      # Started : #{started_at.iso8601}

    HEADER

    if exit_code == 0
      puts "GREEN  #{summary}  seed=#{seed}"
    else
      # Emit the "rspec ./path:line" re-run lines so failures are actionable at a glance
      failed_lines = output.scan(/^rspec .+/).join("\n")
      puts "RED  #{summary}  seed=#{seed}"
      puts ""
      puts failed_lines unless failed_lines.empty?
    end

    puts "Log    #{log_file}"

    # Propagate exit status so CI / shell callers see a non-zero return on failure
    exit exit_code if exit_code != 0
  end
end

private

# Delete a log file and any Capybara screenshot PNGs it references.
# Screenshot paths appear on lines like:
#   [Screenshot Image]: /path/to/tmp/capybara/failures_xxx.png
#
# Security: only delete files that:
#   - live in the known Capybara screenshot directory
#   - have a filename matching the expected failures_r_spec_*.png pattern
# This prevents a tampered log from deleting arbitrary files on the system —
# the permissions needed to edit a log file may differ from those needed to
# delete other files, so we constrain the delete target precisely.
CAPYBARA_SCREENSHOT_DIR = Rails.root.join("tmp", "capybara").to_s.freeze
CAPYBARA_SCREENSHOT_RE  = /\Afailures_r_spec_.+\.png\z/.freeze

def delete_log_and_screenshots(log_path)
  screenshots = File.readlines(log_path, chomp: true)
                    .grep(/\[Screenshot Image\]: (.+\.png)/) { $1 }
  screenshots.each do |png|
    path = Pathname.new(png)
    next unless path.dirname.to_s == CAPYBARA_SCREENSHOT_DIR
    next unless CAPYBARA_SCREENSHOT_RE.match?(path.basename.to_s)
    File.delete(png) if File.exist?(png)
  end
  File.delete(log_path)
end
