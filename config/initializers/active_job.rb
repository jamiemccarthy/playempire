# Defer `perform_later` to after the surrounding Active Record transaction
# commits, and drop the enqueue entirely if it rolls back.
#
# Rails 8.1 defaults `enqueue_after_transaction_commit` to false, so a job
# enqueued inside a transaction goes to the queue right away. With Solid Queue
# sharing the primary database, a worker can pick that job up before the
# transaction commits (and fail to find the record) or after it rolls back
# (acting on data that never existed).
#
# Set on ActiveJob::Base rather than ApplicationJob so it also covers jobs Rails
# enqueues on our behalf — notably ActionMailer::MailDeliveryJob, which backs
# `deliver_later` and does not inherit from ApplicationJob.
#
# Opt a single job back into immediate enqueueing with:
#   self.enqueue_after_transaction_commit = false
#
# For non-job side effects, use ActiveRecord.after_all_transactions_commit.
ActiveSupport.on_load(:active_job) do
  ActiveJob::Base.enqueue_after_transaction_commit = true
end
