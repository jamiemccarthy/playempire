class ApplicationJob < ActiveJob::Base
  # Automatically retry jobs that encountered a deadlock
  # retry_on ActiveRecord::Deadlocked

  # A job queued for a record that has since been destroyed (a game's start or
  # reminder job, after an admin destroys the game) has nothing left to do.
  discard_on ActiveJob::DeserializationError
end
