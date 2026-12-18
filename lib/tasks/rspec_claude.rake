require "open3"
require "shellwords"
require "fileutils"

# rspec:claude — run RSpec with full output logged for review.
#
# Usage:
#   bundle exec rake rspec:claude                                  # full suite
#   bundle exec rake rspec:claude ARGS="spec/models/foo_spec.rb"  # specific file(s)
#   bundle exec rake rspec:claude ARGS="spec/foo_spec.rb -e 'does a thing'"  # one example by name
#   bundle exec rake rspec:claude ARGS="--seed 1234"              # specific seed
#   bundle exec rake rspec:claude ARGS="--seed 1234 --bisect"     # bisect a failure
#
# Output:
#   Happy path — one line: GREEN  N examples, 0 failures  in 1 minute 21 seconds  seed=XXXXX
#   Failures   — summary + failed-example list + log path
#   Slower     — a SLOWER line when a green full run took much longer than the
#                last one in the logs. It never fails the run.
#   The log ends with the 10 slowest examples (RSpec's --profile).
#
# Logs:
#   Full output (including backtraces) written to tmp/rspec_claude_runs/
#   with seed embedded in the filename for easy grepping.
#   Files older than 30 days are purged automatically on each run.
#   When a log file is deleted, any Capybara screenshot PNGs it references
#   are also deleted (prevents orphaned screenshots from accumulating).
#
# CSS:
#   System specs load app/assets/builds/*.css as it is on disk. Only bin/dev's
#   watcher, dartsass:build, or test:prepare (which bare RSpec never runs)
#   rebuild it, so the task runs dartsass:build first whenever a stylesheet is
#   newer than the build, or there is no build yet.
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

    build_css_if_stale

    extra_args = ENV.fetch("ARGS", "")
    # Always pass --order random so RSpec prints "Randomized with seed N" in its
    # output, making the seed capturable for bisect/replay.  config.order = :random
    # in spec_helper randomises the run but doesn't print the seed; the CLI flag does.
    # Skip if the caller already specified --order (e.g. ARGS="--order defined").
    order_flag = extra_args.include?("--order") ? [] : [ "--order", "random" ]
    # Split the way a shell does, so a quoted argument such as -e 'some name' stays whole.
    profile_flag = extra_args.include?("--profile") ? [] : [ "--profile", "10" ]
    cmd        = [ "bundle", "exec", "rspec", *order_flag, *profile_flag, *Shellwords.split(extra_args) ]
    started_at = Time.now

    # NO_COVERAGE=1 disables SimpleCov — faster runs, no coverage/ churn.
    # SimpleCov.start should be guarded by this flag in spec/rails_helper.rb.
    output, status = Open3.capture2e({ "NO_COVERAGE" => "1" }, *cmd)
    exit_code = status.exitstatus

    # Parse the seed RSpec chose (or was given)
    seed    = output[/Randomized with seed (\d+)/, 1] || "unknown"
    # Last summary line — e.g. "1173 examples, 0 failures, 1 pending"
    summary = output.lines.grep(/^\d+ examples?, /).last&.strip || "(no summary)"
    # RSpec's own run time, absent if it never got as far as running the specs.
    elapsed  = output[RSPEC_FINISHED_RE, 1]
    summary += "  in #{round_run_time(elapsed)}" if elapsed

    previous = last_green_full_run(log_dir) if exit_code == 0 && extra_args.strip.empty?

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
      if previous && elapsed && much_slower?(rspec_seconds(elapsed), rspec_seconds(previous))
        puts "SLOWER  the last full run took #{round_run_time(previous)}; the log lists the slowest examples"
      end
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

RSPEC_FINISHED_RE = /^Finished in (.+?) \(/

# The run time RSpec printed in the newest log of a green run of the whole
# suite, or nil.
def last_green_full_run(log_dir)
  Dir.glob("#{log_dir}/*.txt").sort.reverse_each do |path|
    log = File.read(path)
    next unless log[/^# Command : (.+)$/, 1] == "bundle exec rspec --order random --profile 10"
    next unless log.match?(/^\d+ examples?, 0 failures(?!.*error)/)
    return log[RSPEC_FINISHED_RE, 1]
  end
  nil
end

# Fractions of a second matter only in a run shorter than a minute.
def round_run_time(text)
  text.include?("minute") ? text.sub(/\.\d+/, "") : text
end

# "4 minutes 28.5 seconds" → 268.5
def rspec_seconds(text)
  text[/(\d+) minute/, 1].to_i * 60 + text[/([\d.]+) second/, 1].to_f
end

# Identical runs vary by 10 seconds or more on a suite of a few minutes, so a
# difference counts only when it is large both in seconds and in proportion.
def much_slower?(now, before)
  now - before > 15 && now > before * 1.25
end

# Rebuild the CSS when any stylesheet is newer than the oldest built file, or
# nothing has been built. Takes about a second; skipped when the build is
# current.
def build_css_if_stale
  sources = Dir.glob(Rails.root.join("app/assets/stylesheets/**/*.{scss,sass,css}"))
  return if sources.empty?

  builds = Dir.glob(Rails.root.join("app/assets/builds/*.css"))
  return if builds.any? && sources.map { File.mtime(it) }.max <= builds.map { File.mtime(it) }.min

  output, status = Open3.capture2e("bin/rails", "dartsass:build", chdir: Rails.root.to_s)
  if status.success?
    puts "CSS    rebuilt: app/assets/builds/ was missing or older than a stylesheet"
  else
    puts "RED  dartsass:build failed, so specs were not run"
    puts output
    exit 1
  end
end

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
