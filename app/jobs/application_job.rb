class ApplicationJob < ActiveJob::Base
  # GET /up/jobs (JobQueueHealth) reports a run longer than this as stuck. A job
  # meant to run longer sets its own `self.max_runtime = ...`.
  class_attribute :max_runtime, instance_accessor: false, default: 1.hour

  # Automatically retry jobs that encountered a deadlock
  # retry_on ActiveRecord::Deadlocked

  # A job queued for a record that has since been destroyed (a game's start or
  # reminder job, after an admin destroys the game) has nothing left to do.
  discard_on ActiveJob::DeserializationError
end
