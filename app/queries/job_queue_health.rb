# Whether Solid Queue is getting through its work, read straight from its tables so the answer doesn't depend on
# the queue itself running. Health::JobsController serves it at GET /up/jobs for the uptime monitor.
class JobQueueHealth
  # Solid Queue runs all three inside Puma (SOLID_QUEUE_IN_PUMA); each heartbeats every minute.
  REQUIRED_PROCESS_KINDS = %w[Worker Dispatcher Scheduler].freeze

  # A job that is due but hasn't started in this long means every worker thread that could run it is busy or stuck.
  MAX_READY_WAIT = 30.minutes

  # One line per failed check, empty when all pass.
  def self.problems(now: Time.current) = new(now: now).problems

  def initialize(now:)
    @now = now
  end

  def problems = [ *silent_processes, stalled_queue, *overdue_jobs ].compact

  private

  def silent_processes
    alive = SolidQueue::Process.where(last_heartbeat_at: (@now - SolidQueue.process_alive_threshold)..)
      .reject { |process| draws_animations_only?(process) }.map(&:kind)
    (REQUIRED_PROCESS_KINDS - alive).map do |kind|
      "#{kind}: no heartbeat in the last #{minutes(SolidQueue.process_alive_threshold)} minutes"
    end
  end

  # The worker that only draws animations (config/queue.yml) doesn't stand in for the one that runs everything else.
  # If it stops, its jobs wait, and stalled_queue reports them.
  def draws_animations_only?(process) = process.metadata.to_h["queues"] == SliceRenderJob.queue_name

  # Ready executions hold only jobs that are due now; one scheduled for later waits in scheduled_executions.
  def stalled_queue
    queue, oldest = SolidQueue::ReadyExecution.order(:created_at).pick(:queue_name, :created_at)
    return if oldest.nil? || @now - oldest <= MAX_READY_WAIT

    "Queue stalled: a job in #{queue} has waited #{minutes(@now - oldest)} minutes to start"
  end

  # At most one claimed execution per worker thread, so loading them all is cheap.
  def overdue_jobs
    SolidQueue::ClaimedExecution.joins(:job).pluck("solid_queue_jobs.class_name", :created_at).filter_map do |class_name, claimed_at|
      limit = max_runtime_for(class_name)
      next if @now - claimed_at <= limit

      "#{class_name}: running for #{minutes(@now - claimed_at)} minutes, limit #{minutes(limit)}"
    end
  end

  # A job class outside ApplicationJob (Action Mailer's, Solid Queue's recurring command runner) or one since
  # removed gets ApplicationJob's default.
  def max_runtime_for(class_name)
    job_class = class_name.safe_constantize
    job_class.respond_to?(:max_runtime) ? job_class.max_runtime : ApplicationJob.max_runtime
  end

  def minutes(seconds) = (seconds / 60).floor
end
