# Copy to config/initializers/scheduled_job_logging.rb, with
# scheduled_job_logging_spec.rb beside it in spec/config/. The rails-stack
# skill's references/configuration.md § "Logging" says when it is worth it.
#
# The jobs config/recurring.yml runs every hour or more often log their
# "Enqueued", "Performing" and "Performed" lines at debug, which production's
# RAILS_LOG_LEVEL=info hides. A job that runs every few minutes otherwise
# writes those lines on every run whether or not it did anything, and each
# line counts against the log service's allowance.
#
# Only those routine lines move. A failure ("Error performing", "Failed
# enqueuing"), a retry or a discard keeps its own level, and so does anything
# a job logs itself. spec/config/scheduled_job_logging_spec.rb checks that
# every task in config/recurring.yml running at least hourly is listed here.
#
# rails_semantic_logger replaces Rails' Active Job log subscriber with its
# own, so this patches that one. Its private log_with_formatter takes an
# explicit `level:` for everything except the routine lines, which use its
# default of :info (rails_semantic_logger 5.2.0). The spec fails if a new
# version changes that.
#
# The replacement runs after initializers, and only finds Rails' subscriber if
# its file has loaded by then. With eager loading (production, CI) it has;
# without, it loads later and stays attached. Requiring it here gives a local
# spec run the same subscriber as production.
require "active_job/log_subscriber"
require "rails_semantic_logger"

module ScheduledJobLogging
  # A task in config/recurring.yml written as `command:` rather than `class:`
  # runs as SolidQueue::RecurringJob.
  JOBS_LOGGED_AT_DEBUG = %w[
    SolidCable::TrimJob
    SolidQueue::RecurringJob
  ].freeze

  private

  def log_with_formatter(level: nil, **kw_args, &block)
    level ||= JOBS_LOGGED_AT_DEBUG.include?(kw_args[:event].payload[:job]&.class&.name) ? :debug : :info
    super(level: level, **kw_args, &block)
  end
end

RailsSemanticLogger::ActiveJob::LogSubscriber.prepend(ScheduledJobLogging)
