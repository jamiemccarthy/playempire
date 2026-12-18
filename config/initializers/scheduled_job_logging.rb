# The jobs config/recurring.yml runs every hour or more often log their
# "Enqueued", "Performing" and "Performed" lines at debug, which production's
# RAILS_LOG_LEVEL=info hides. Several run every minute, and those three lines
# for every run were most of the log when nothing else was happening; each log
# line counts against the BetterStack allowance.
#
# Only those routine lines move. A failure ("Error performing", "Failed
# enqueuing"), a retry or a discard keeps its own level, and so does anything
# a job logs itself. spec/config/scheduled_job_logging_spec.rb checks that
# every task in config/recurring.yml running at least hourly is listed here.
#
# rails_semantic_logger replaces Rails' Active Job log subscriber with its
# own, so this patches that one. Its private log_with_formatter takes an
# explicit `level:` for everything except the routine lines, which use its
# default of :info.
#
# The replacement runs after initializers, and only finds Rails' subscriber if
# its file has loaded by then. With eager loading (production, CI) it has;
# without, it loads later and stays attached. Requiring it here makes every
# environment where rails_semantic_logger's `semantic` setting is on (all but
# development) use the same subscriber as production.
require "active_job/log_subscriber"
require "rails_semantic_logger"

module ScheduledJobLogging
  JOBS_LOGGED_AT_DEBUG = %w[
    BackupFreshnessJob
    BackupUploadJob
    GameEvaluationJob
    GameReconciliationJob
    GameStatusRefreshJob
    PurgeExpiredSignupSessionsJob
    ScrollbackSweepJob
    SolidCable::TrimJob
    SolidQueue::RecurringJob
    WorldSnapshotCaptureJob
  ].freeze

  private

  def log_with_formatter(level: nil, **kw_args, &block)
    level ||= JOBS_LOGGED_AT_DEBUG.include?(kw_args[:event].payload[:job]&.class&.name) ? :debug : :info
    super(level: level, **kw_args, &block)
  end
end

RailsSemanticLogger::ActiveJob::LogSubscriber.prepend(ScheduledJobLogging)
